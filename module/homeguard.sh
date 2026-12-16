#!/system/bin/sh
# Guard against the BOOX "app freeze" feature (android.onyx.utils.ApplicationFreezeHelper in the framework). It disables third-party
# apps (the launcher, Magisk, Moon Reader, WebUI X) with state DISABLED_USER and lastDisabledCaller "android", and the launcher then
# vanishes, leaving only the empty Settings FallbackHome. Every minute:
#   - a third-party package disabled by caller "android" (= the freeze feature, not you or a shell command) is enabled again;
#   - the chosen launcher (ctl.sh home set) is made the HOME handler again if it is not.
# Apps you disable yourself (Settings, pm disable-user from a shell) have another caller and are left alone.
MODDIR=${0%/*}
HF=/data/adb/onyxepd.home
LOG=/data/adb/onyxepd.log
while [ "$(getprop sys.boot_completed)" != 1 ]; do sleep 5; done
sleep 90
while :; do
    # touch /data/adb/onyxepd.nofreezeguard to keep apps you freeze on purpose in the BOOX freeze feature frozen
    [ -f /data/adb/onyxepd.nofreezeguard ] || for pk in $(pm list packages -d -3 2>/dev/null | sed 's/package://'); do
        [ -n "$pk" ] || continue
        if dumpsys package "$pk" 2>/dev/null | grep -q "lastDisabledCaller: android"; then
            pm enable "$pk" >/dev/null 2>&1 && echo "$(date '+%F %T') guard: $pk was frozen by the system, enabled again" >> "$LOG"
        fi
    done
    if [ -s "$HF" ]; then
        c=$(cat "$HF")
        cur=$(cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.HOME 2>/dev/null | tail -1)
        if [ -n "$cur" ] && [ "$cur" != "$c" ]; then
            echo "$(date '+%F %T') guard: HOME is '$cur', expected '$c'; repairing" >> "$LOG"
            sh "$MODDIR/ctl.sh" home apply
        fi
    fi
    sleep 45
done
