import android.app.AlarmManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.os.Looper;
import android.os.PowerManager;
import android.os.SystemClock;

/** Re-arm the existing BOOX shutdown alarm using the native system PendingIntent. */
public class ShutdownAlarm {
    public static void main(String[] args) throws Exception {
        long delay = Long.parseLong(args[0]);
        if (delay <= 0 || delay >= Integer.MAX_VALUE) {
            return;
        }

        Looper.prepareMainLooper();
        Class<?> at = Class.forName("android.app.ActivityThread");
        Object thread = at.getMethod("systemMain").invoke(null);
        Context context = (Context) at.getMethod("getSystemContext").invoke(thread);
        PowerManager power = (PowerManager) context.getSystemService(Context.POWER_SERVICE);
        if (power.isInteractive()) {
            return;
        }

        // FLAG_NO_CREATE ensures we can only postpone the firmware's own alarm.
        Intent intent = new Intent("onyx_auto_shutdown");
        PendingIntent alarm = PendingIntent.getBroadcast(context, 0, intent,
                PendingIntent.FLAG_NO_CREATE);
        if (alarm == null) {
            throw new IllegalStateException("BOOX shutdown alarm not available");
        }
        AlarmManager manager = (AlarmManager) context.getSystemService(Context.ALARM_SERVICE);
        manager.setExact(AlarmManager.ELAPSED_REALTIME_WAKEUP,
                SystemClock.elapsedRealtime() + delay, alarm);
        // A wakeup racing with this request must not leave a shutdown alarm
        // armed after the framework has cancelled its standby alarms.
        if (power.isInteractive()) {
            manager.cancel(alarm);
            return;
        }
        System.out.println("deferred");
    }
}
