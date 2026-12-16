#!/system/bin/sh
# Guard against the BOOX "app freeze" feature (android.onyx.utils.ApplicationFreezeHelper in the framework). It disables third-party
# apps (the launcher, Magisk, Moon Reader, WebUI X) with state DISABLED_USER and lastDisabledCaller "android", and the launcher then
# vanishes, leaving only the empty Settings FallbackHome. Every two minutes:
#   - a third-party package disabled by caller "android" (= the freeze feature, not you or a shell command) is enabled again;
#   - the chosen launcher (ctl.sh home set) is made the HOME handler again if it is not.
# Apps you disable yourself (Settings, pm disable-user from a shell) have another caller and are left alone.
MODDIR=${0%/*}
HF=/data/adb/onyxepd.home
LOG=/data/adb/onyxepd.log
while [ "$(getprop sys.boot_completed)" != 1 ]; do sleep 5; done
sleep 25
N=0
SEEN=""   # disabled packages already judged "not the freeze feature": not asked again until they are enabled and disabled anew
while :; do
    # touch /data/adb/onyxepd.nofreezeguard to keep apps you freeze on purpose in the BOOX freeze feature frozen
    if [ ! -f /data/adb/onyxepd.nofreezeguard ]; then
        NEW=""
        for pk in $(pm list packages -d -3 2>/dev/null | sed 's/package://'); do
            [ -n "$pk" ] || continue
            case " $SEEN " in *" $pk "*) NEW="$NEW $pk"; continue ;; esac
            # frozen by the system (caller android) or by the Onyx app (com.onyx), and a real app with a launcher icon
            # (Google service packages without an icon, disabled by the firmware on purpose, are left alone)
            D=$(dumpsys package "$pk" 2>/dev/null)
            if echo "$D" | grep -qE "lastDisabledCaller: (android|com\.onyx)$" && echo "$D" | grep -q "android.intent.category.LAUNCHER"; then
                pm enable "$pk" >/dev/null 2>&1 && echo "$(date '+%F %T') guard: $pk was frozen by the system, enabled again" >> "$LOG"
            else
                NEW="$NEW $pk"
            fi
        done
        SEEN=$NEW
    fi
    if [ -s "$HF" ]; then
        c=$(cat "$HF")
        cur=$(cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.HOME 2>/dev/null | tail -1)
        if [ -n "$cur" ] && [ "$cur" != "$c" ]; then
            echo "$(date '+%F %T') guard: HOME is '$cur', expected '$c'; repairing" >> "$LOG"
            sh "$MODDIR/ctl.sh" home apply
        fi
    fi
    # right after boot the system freezes apps in waves: look often at first, then rarely
    N=$((N + 1)); if [ $N -le 6 ]; then sleep 20; else sleep 120; fi
done
