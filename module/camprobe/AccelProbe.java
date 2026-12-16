import android.content.Context;
import android.hardware.Sensor;
import android.hardware.SensorEvent;
import android.hardware.SensorEventListener;
import android.hardware.SensorManager;
import android.os.Handler;
import android.os.HandlerThread;
import android.os.Looper;

/**
 * One-shot "is the reader in a hand?" probe: listens to the accelerometer for a
 * moment and prints ONE json line: mean gravity vector, tilt from flat, and the
 * jitter (std-dev of the vector around its mean, m/s^2). A reader lying on a
 * table has jitter ~0.00x; a hand always adds tremor and tilt.
 * Run:  CLASSPATH=/data/local/tmp/camprobe.jar app_process /system/bin AccelProbe [ms]
 */
public class AccelProbe {
    static double sx, sy, sz, sxx, syy, szz;
    static int n;

    public static void main(String[] args) throws Exception {
        int ms = args.length > 0 ? Integer.parseInt(args[0]) : 1500;
        String err = null;
        try {
            Looper.prepareMainLooper();
            Class<?> at = Class.forName("android.app.ActivityThread");
            Object thread = at.getMethod("systemMain").invoke(null);
            Context sys = (Context) at.getMethod("getSystemContext").invoke(thread);
            SensorManager sm = (SensorManager) sys.getSystemService(Context.SENSOR_SERVICE);
            Sensor acc = sm.getDefaultSensor(Sensor.TYPE_ACCELEROMETER);
            HandlerThread ht = new HandlerThread("accel");
            ht.start();
            SensorEventListener l = new SensorEventListener() {
                public synchronized void onSensorChanged(SensorEvent e) {
                    double x = e.values[0], y = e.values[1], z = e.values[2];
                    sx += x; sy += y; sz += z; sxx += x * x; syy += y * y; szz += z * z; n++;
                }
                public void onAccuracyChanged(Sensor s, int a) {}
            };
            sm.registerListener(l, acc, 20000 /* 50 Hz */, new Handler(ht.getLooper()));
            Thread.sleep(ms);
            sm.unregisterListener(l);
        } catch (Throwable e) { err = e.toString(); }
        StringBuilder sb = new StringBuilder("{");
        synchronized (AccelProbe.class) {
            if (n > 1) {
                double mx = sx / n, my = sy / n, mz = sz / n;
                double var = (sxx / n - mx * mx) + (syy / n - my * my) + (szz / n - mz * mz);
                double g = Math.sqrt(mx * mx + my * my + mz * mz);
                double tilt = Math.toDegrees(Math.acos(Math.min(1, Math.abs(mz) / g)));
                sb.append(String.format(java.util.Locale.US,
                    "\"n\":%d,\"x\":%.2f,\"y\":%.2f,\"z\":%.2f,\"tilt\":%.1f,\"jitter\":%.4f", n, mx, my, mz, tilt, Math.sqrt(Math.max(0, var))));
            } else sb.append("\"n\":").append(n);
        }
        if (err != null) sb.append(",\"error\":\"").append(err.replace("\"", "'")).append("\"");
        System.out.println(sb.append("}"));
        System.out.flush();
        Runtime.getRuntime().halt(err == null ? 0 : 1);
    }
}
