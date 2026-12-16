import android.content.Context;
import android.hardware.Sensor;
import android.hardware.SensorEvent;
import android.hardware.SensorEventListener;
import android.hardware.SensorManager;
import android.hardware.TriggerEvent;
import android.hardware.TriggerEventListener;
import android.os.Handler;
import android.os.HandlerThread;
import android.os.Looper;

import java.io.FileWriter;

/**
 * Event-driven "in a hand or on a table?" watcher. No polling: it arms the
 * hardware motion_detect / stationary_detect trigger sensors (they run on the
 * sensor co-processor, the CPU is not woken) and writes "<held|still> <epoch>" to
 * the state file only when something happens. After a "stationary" event it takes
 * ONE short accelerometer sample: a device that is still but tilted (propped up or
 * held for reading) stays "held".
 *   app_process /system/bin MotionWatch <statefile> [log]
 */
public class MotionWatch {
    static SensorManager sm;
    static Sensor motion, still, acc;
    static String stateFile;
    static boolean verbose;
    static Handler h, hs;   // h: logic thread, hs: sensor callbacks (must not be blocked by sample())
    static String state = "";

    static void emit(String why, String st, double tilt, double jitter) {
        long now = System.currentTimeMillis() / 1000;
        if (verbose) System.out.println(String.format(java.util.Locale.US,
            "%d %s -> %s tilt=%.1f jitter=%.3f", now, why, st, tilt, jitter));
        if (!st.equals(state) || !st.equals("held")) {
            state = st;
            try (FileWriter w = new FileWriter(stateFile)) { w.write(st + " " + now + "\n"); } catch (Throwable e) { System.out.println("write: " + e); }
        }
        System.out.flush();
    }

    static final TriggerEventListener onMotion = new TriggerEventListener() {
        @Override public void onTrigger(TriggerEvent e) {
            emit("motion_detect", "held", -1, -1);
            sm.requestTriggerSensor(onStill, still);      // now wait for it to settle
        }
    };
    static final TriggerEventListener onStill = new TriggerEventListener() {
        @Override public void onTrigger(TriggerEvent e) {
            h.post(() -> {                                  // one short accelerometer look
                double[] tj = sample(500);
                boolean held = tj[0] > 8 || tj[1] > 0.06;
                emit("stationary_detect", held ? "held" : "still", tj[0], tj[1]);
                sm.requestTriggerSensor(onMotion, motion);  // next: wait for movement
                if (held) sm.requestTriggerSensor(onStill, still);  // tilted & quiet: look again when it re-settles
            });
        }
    };

    static double[] sample(int ms) {
        final double[] a = new double[7];                   // n,sx,sy,sz,sxx,syy,szz
        SensorEventListener l = new SensorEventListener() {
            public void onSensorChanged(SensorEvent e) {
                double x = e.values[0], y = e.values[1], z = e.values[2];
                synchronized (a) { a[0]++; a[1] += x; a[2] += y; a[3] += z; a[4] += x * x; a[5] += y * y; a[6] += z * z; }
            }
            public void onAccuracyChanged(Sensor s, int c) {}
        };
        sm.registerListener(l, acc, 20000, hs);
        try { Thread.sleep(ms); } catch (InterruptedException ignored) {}
        sm.unregisterListener(l);
        synchronized (a) {
            if (a[0] < 2) return new double[] { 0, 0 };
            double mx = a[1] / a[0], my = a[2] / a[0], mz = a[3] / a[0];
            double var = (a[4] / a[0] - mx * mx) + (a[5] / a[0] - my * my) + (a[6] / a[0] - mz * mz);
            double g = Math.sqrt(mx * mx + my * my + mz * mz);
            double tilt = Math.toDegrees(Math.acos(Math.min(1, Math.abs(mz) / g)));
            return new double[] { tilt, Math.sqrt(Math.max(0, var)) };
        }
    }

    public static void main(String[] args) throws Exception {
        stateFile = args.length > 0 ? args[0] : "/data/local/tmp/motion.state";
        verbose = args.length > 1 && args[1].equals("log");
        Looper.prepareMainLooper();
        Class<?> at = Class.forName("android.app.ActivityThread");
        Object thread = at.getMethod("systemMain").invoke(null);
        Context sys = (Context) at.getMethod("getSystemContext").invoke(thread);
        sm = (SensorManager) sys.getSystemService(Context.SENSOR_SERVICE);
        motion = sm.getDefaultSensor(Sensor.TYPE_MOTION_DETECT);
        still = sm.getDefaultSensor(Sensor.TYPE_STATIONARY_DETECT);
        acc = sm.getDefaultSensor(Sensor.TYPE_ACCELEROMETER);
        if (motion == null || still == null || acc == null) { System.out.println("missing sensor"); System.exit(2); }
        HandlerThread ht = new HandlerThread("motionwatch");
        ht.start();
        h = new Handler(ht.getLooper());
        HandlerThread ht2 = new HandlerThread("motionwatch-sensor");
        ht2.start();
        hs = new Handler(ht2.getLooper());
        // initial state from one look, then arm: motion if it is still, stationary if it is moving
        h.post(() -> {
            double[] tj = sample(500);
            boolean held = tj[0] > 8 || tj[1] > 0.06;
            emit("start", held ? "held" : "still", tj[0], tj[1]);
            if (held) sm.requestTriggerSensor(onStill, still);
            sm.requestTriggerSensor(onMotion, motion);
        });
        Looper.loop();
    }
}
