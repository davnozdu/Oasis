import android.content.Context;
import android.graphics.ImageFormat;
import android.hardware.camera2.*;
import android.hardware.camera2.params.StreamConfigurationMap;
import android.media.Image;
import android.media.ImageReader;
import android.os.Handler;
import android.os.HandlerThread;
import android.os.Looper;
import android.util.Size;
import android.view.Surface;

import java.nio.ByteBuffer;
import java.util.Arrays;
import java.util.Collections;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;

/**
 * One-shot ambient colour probe: opens the camera for a fraction of a second,
 * lets AE/AWB converge on a tiny YUV stream, prints ONE json line and exits.
 * Run as shell:  CLASSPATH=/data/local/tmp/camprobe.dex app_process /system/bin CamProbe
 * No app, no service, nothing stays resident.
 */
public class CamProbe {
    static final int MAX_FRAMES = 40;
    static final long TIMEOUT_MS = 6000;

    static volatile CaptureResult lastResult;
    static volatile double[] lastYuv;           // mean Y,U,V (0..255) over the centre
    static volatile int frames, settled;
    static final CountDownLatch done = new CountDownLatch(1);
    static volatile String error;
    static boolean raw;          // "raw": AWB off, unity gains/identity CCM -> plain sensor-ish colour
    static int aeComp;           // exposure compensation steps (negative = darker, keeps colours unclipped)

    public static void main(String[] args) throws Exception {
        raw = args.length > 0 && args[0].equals("raw");
        if (args.length > 1) aeComp = Integer.parseInt(args[1]);
        long t0 = System.nanoTime();
        try {
            Looper.prepareMainLooper();
            Class<?> at = Class.forName("android.app.ActivityThread");
            Object thread = at.getMethod("systemMain").invoke(null);
            Context sys = (Context) at.getMethod("getSystemContext").invoke(thread);
            Context ctx = sys.createPackageContext("com.android.shell", 0);
            run(ctx);
        } catch (Throwable e) {
            error = e.toString();
        }
        long ms = (System.nanoTime() - t0) / 1000000;
        System.out.println(json(ms));
        System.out.flush();
        Runtime.getRuntime().halt(error == null ? 0 : 1);   // do not wait for binder threads
    }

    static void run(Context ctx) throws Exception {
        CameraManager cm = (CameraManager) ctx.getSystemService(Context.CAMERA_SERVICE);
        String id = cm.getCameraIdList()[0];
        CameraCharacteristics cc = cm.getCameraCharacteristics(id);
        StreamConfigurationMap map = cc.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP);
        Size best = null;
        for (Size s : map.getOutputSizes(ImageFormat.YUV_420_888))
            if (s.getWidth() >= 320 && (best == null || s.getWidth() * s.getHeight() < best.getWidth() * best.getHeight())) best = s;
        if (best == null) best = map.getOutputSizes(ImageFormat.YUV_420_888)[0];

        HandlerThread ht = new HandlerThread("camprobe");
        ht.start();
        final Handler h = new Handler(ht.getLooper());

        final ImageReader reader = ImageReader.newInstance(best.getWidth(), best.getHeight(), ImageFormat.YUV_420_888, 3);
        reader.setOnImageAvailableListener(r -> {
            Image img = r.acquireLatestImage();
            if (img != null) { try { lastYuv = yuvMean(img); } finally { img.close(); } }
        }, h);

        final Object[] camHolder = new Object[1];
        cm.openCamera(id, new CameraDevice.StateCallback() {
            @Override public void onOpened(CameraDevice cam) {
                camHolder[0] = cam;
                try {
                    final Surface sf = reader.getSurface();
                    cam.createCaptureSession(Collections.singletonList(sf), new CameraCaptureSession.StateCallback() {
                        @Override public void onConfigured(CameraCaptureSession s) {
                            try {
                                CaptureRequest.Builder b = cam.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW);
                                b.addTarget(sf);
                                b.set(CaptureRequest.CONTROL_MODE, CaptureRequest.CONTROL_MODE_AUTO);
                                b.set(CaptureRequest.CONTROL_AE_MODE, CaptureRequest.CONTROL_AE_MODE_ON);
                                b.set(CaptureRequest.CONTROL_AE_EXPOSURE_COMPENSATION, aeComp);
                                if (raw) {
                                    b.set(CaptureRequest.CONTROL_AWB_MODE, CaptureRequest.CONTROL_AWB_MODE_OFF);
                                    b.set(CaptureRequest.COLOR_CORRECTION_MODE, CaptureRequest.COLOR_CORRECTION_MODE_TRANSFORM_MATRIX);
                                    b.set(CaptureRequest.COLOR_CORRECTION_GAINS, new android.hardware.camera2.params.RggbChannelVector(1f, 1f, 1f, 1f));
                                    b.set(CaptureRequest.COLOR_CORRECTION_TRANSFORM, new android.hardware.camera2.params.ColorSpaceTransform(
                                        new int[] {1,1,0,1,0,1, 0,1,1,1,0,1, 0,1,0,1,1,1}));
                                } else {
                                    b.set(CaptureRequest.CONTROL_AWB_MODE, CaptureRequest.CONTROL_AWB_MODE_AUTO);
                                }
                                b.set(CaptureRequest.FLASH_MODE, CaptureRequest.FLASH_MODE_OFF);
                                s.setRepeatingRequest(b.build(), new CameraCaptureSession.CaptureCallback() {
                                    @Override public void onCaptureCompleted(CameraCaptureSession ss, CaptureRequest rq, TotalCaptureResult res) {
                                        lastResult = res;
                                        frames++;
                                        Integer ae = res.get(CaptureResult.CONTROL_AE_STATE);
                                        Integer awb = res.get(CaptureResult.CONTROL_AWB_STATE);
                                        boolean ok = ae != null && awb != null
                                            && (ae == CaptureResult.CONTROL_AE_STATE_CONVERGED || ae == CaptureResult.CONTROL_AE_STATE_LOCKED)
                                            && (raw || awb == CaptureResult.CONTROL_AWB_STATE_CONVERGED || awb == CaptureResult.CONTROL_AWB_STATE_LOCKED);
                                        settled = ok ? settled + 1 : 0;
                                        if (settled >= 3 || frames >= MAX_FRAMES) done.countDown();
                                    }
                                }, h);
                            } catch (Throwable e) { error = e.toString(); done.countDown(); }
                        }
                        @Override public void onConfigureFailed(CameraCaptureSession s) { error = "configure failed"; done.countDown(); }
                    }, h);
                } catch (Throwable e) { error = e.toString(); done.countDown(); }
            }
            @Override public void onDisconnected(CameraDevice cam) { error = "disconnected"; done.countDown(); }
            @Override public void onError(CameraDevice cam, int err) { error = "camera error " + err; done.countDown(); }
        }, h);

        if (!done.await(TIMEOUT_MS, TimeUnit.MILLISECONDS) && error == null) error = "timeout";
        Object cam = camHolder[0];
        if (cam != null) ((CameraDevice) cam).close();
        Thread.sleep(150);
    }

    /** mean Y/U/V over the central half of the frame */
    static double[] yuvMean(Image img) {
        Image.Plane[] p = img.getPlanes();
        int w = img.getWidth(), h = img.getHeight();
        long sy = 0, su = 0, sv = 0, ny = 0, nc = 0;
        ByteBuffer by = p[0].getBuffer(), bu = p[1].getBuffer(), bv = p[2].getBuffer();
        int rsY = p[0].getRowStride(), psY = p[0].getPixelStride();
        int rsU = p[1].getRowStride(), psU = p[1].getPixelStride();
        int rsV = p[2].getRowStride(), psV = p[2].getPixelStride();
        for (int y = h / 4; y < 3 * h / 4; y++) {
            for (int x = w / 4; x < 3 * w / 4; x++) {
                sy += by.get(y * rsY + x * psY) & 0xff; ny++;
                if (((x | y) & 1) == 0) {
                    su += bu.get((y / 2) * rsU + (x / 2) * psU) & 0xff;
                    sv += bv.get((y / 2) * rsV + (x / 2) * psV) & 0xff;
                    nc++;
                }
            }
        }
        return new double[] { (double) sy / ny, (double) su / nc, (double) sv / nc };
    }

    static String json(long ms) {
        StringBuilder sb = new StringBuilder("{");
        sb.append("\"raw\":").append(raw ? 1 : 0).append(",\"ms\":").append(ms).append(",\"frames\":").append(frames).append(",\"settled\":").append(settled);
        CaptureResult r = lastResult;
        if (r != null) {
            Long exp = r.get(CaptureResult.SENSOR_EXPOSURE_TIME);
            Integer iso = r.get(CaptureResult.SENSOR_SENSITIVITY);
            Integer ae = r.get(CaptureResult.CONTROL_AE_STATE), awb = r.get(CaptureResult.CONTROL_AWB_STATE);
            sb.append(",\"exp_us\":").append(exp == null ? -1 : exp / 1000);
            sb.append(",\"iso\":").append(iso == null ? -1 : iso);
            sb.append(",\"ae\":").append(ae).append(",\"awb\":").append(awb);
            android.hardware.camera2.params.RggbChannelVector g = r.get(CaptureResult.COLOR_CORRECTION_GAINS);
            if (g != null) {
                sb.append(String.format(java.util.Locale.US, ",\"gain_r\":%.3f,\"gain_gr\":%.3f,\"gain_gb\":%.3f,\"gain_b\":%.3f",
                    g.getRed(), g.getGreenEven(), g.getGreenOdd(), g.getBlue()));
                sb.append(String.format(java.util.Locale.US, ",\"b_over_r\":%.3f", g.getBlue() / g.getRed()));
            }
            android.util.Rational[] np = r.get(CaptureResult.SENSOR_NEUTRAL_COLOR_POINT);
            if (np != null && np.length == 3)
                sb.append(String.format(java.util.Locale.US, ",\"neutral\":[%.4f,%.4f,%.4f]",
                    np[0].doubleValue(), np[1].doubleValue(), np[2].doubleValue()));
            android.hardware.camera2.params.ColorSpaceTransform t = r.get(CaptureResult.COLOR_CORRECTION_TRANSFORM);
            if (t != null) {
                sb.append(",\"ccm\":[");
                for (int i = 0; i < 3; i++) for (int j = 0; j < 3; j++)
                    sb.append(i + j == 0 ? "" : ",").append(String.format(java.util.Locale.US, "%.3f", t.getElement(j, i).doubleValue()));
                sb.append("]");
            }
        }
        double[] yuv = lastYuv;
        if (yuv != null) {
            double Y = yuv[0], U = yuv[1] - 128, V = yuv[2] - 128;
            double R = Y + 1.402 * V, G = Y - 0.344 * U - 0.714 * V, B = Y + 1.772 * U;
            sb.append(String.format(java.util.Locale.US, ",\"y\":%.1f,\"r\":%.1f,\"g\":%.1f,\"b\":%.1f", Y, R, G, B));
        }
        if (error != null) sb.append(",\"error\":\"").append(error.replace("\"", "'")).append("\"");
        return sb.append("}").toString();
    }
}
