#!/system/bin/sh
# restart.sh — stop the module daemons cleanly, then start them again.
# Kept in a file on purpose: killing by pattern from an inline shell command
# matches the command's own text and takes the shell down with it.
M=/data/adb/modules/onyxepd

stop_one() {
    pidf=$1
    if [ -f "$pidf" ]; then
        p=$(cat "$pidf" 2>/dev/null)
        [ -n "$p" ] && kill "$p" 2>/dev/null
        rm -f "$pidf"
    fi
}

# kill stray copies too: a daemon started before the pid file existed has no
# entry there and would otherwise keep running next to the new one
stop_stray() {
    name=$1
    for d in /proc/[0-9]*; do
        pid=${d#/proc/}
        [ "$pid" = "$$" ] && continue
        [ -r "$d/cmdline" ] || continue
        cmd=$(tr '\0' ' ' < "$d/cmdline" 2>/dev/null)
        case "$cmd" in
        *"sh $M/$name"*) kill "$pid" 2>/dev/null ;;
        esac
    done
}

stop_one /data/adb/onyxepd.cpud.pid
stop_one /data/adb/onyxepd.autolight.pid
stop_stray cpud.sh
stop_stray autolight.sh
sleep 1

case "$1" in
cpu)   [ -f /data/adb/onyxepd.cpud ] && setsid sh "$M/cpud.sh" </dev/null >/dev/null 2>&1 & ;;
light) [ -f /data/adb/onyxepd.autolight ] && setsid sh "$M/autolight.sh" 6 </dev/null >/dev/null 2>&1 & ;;
both|"")
    [ -f /data/adb/onyxepd.cpud ] && setsid sh "$M/cpud.sh" </dev/null >/dev/null 2>&1 &
    [ -f /data/adb/onyxepd.autolight ] && setsid sh "$M/autolight.sh" 6 </dev/null >/dev/null 2>&1 &
    ;;
esac
sleep 2
echo "cpu_min=$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_min_freq)/$(cat /sys/devices/system/cpu/cpu4/cpufreq/scaling_min_freq) br=$(cat /sys/class/backlight/onyx_bl_br/brightness) ct=$(cat /sys/class/backlight/onyx_bl_ct/brightness)"
