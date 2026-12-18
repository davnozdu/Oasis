#!/system/bin/sh
# respawn.sh — reap every module daemon, then start exactly one of each that is
# enabled. Safe to call any time; it never matches itself.
M=/data/adb/modules/onyxepd

for d in /proc/[0-9]*; do
    pid=${d#/proc/}
    [ "$pid" = "$$" ] && continue
    [ -r "$d/cmdline" ] || continue
    cmd=$(tr '\0' ' ' < "$d/cmdline" 2>/dev/null)
    case "$cmd" in
    "sh $M/cpud.sh"*|"sh $M/autolight.sh"*|"sh $M/wake.sh"*|"sh $M/boostd.sh"*|"sh $M/keepalive.sh"*)
        kill "$pid" 2>/dev/null ;;
    esac
done
rm -f /data/adb/onyxepd.cpud.pid /data/adb/onyxepd.autolight.pid \
      /data/adb/onyxepd.wake.pid /data/adb/onyxepd.boost.pid
sleep 1
# Give keepalive's TERM handler time to restore radios and release its lock.
i=0
while [ -f /data/adb/onyxepd.keepalive.pid ] && [ "$i" -lt 10 ]; do
    pid=$(cat /data/adb/onyxepd.keepalive.pid 2>/dev/null)
    [ -n "$pid" ] && [ -d "/proc/$pid" ] || break
    sleep 1
    i=$((i + 1))
done

[ -f /data/adb/onyxepd.cpud ]      && setsid sh "$M/cpud.sh"      </dev/null >/dev/null 2>&1 &
[ -f /data/adb/onyxepd.autolight ] && setsid sh "$M/autolight.sh" 6 </dev/null >/dev/null 2>&1 &
[ -f /data/adb/onyxepd.wake ]      && setsid sh "$M/wake.sh" 1    </dev/null >/dev/null 2>&1 &
[ -f /data/adb/onyxepd.boost.on ]  && setsid sh "$M/boostd.sh"    </dev/null >/dev/null 2>&1 &
[ -f /data/adb/onyxepd.nokeepalive ] || setsid sh "$M/keepalive.sh" </dev/null >/dev/null 2>&1 &
sleep 2

echo "running:"
for d in /proc/[0-9]*; do
    pid=${d#/proc/}
    [ "$pid" = "$$" ] && continue
    [ -r "$d/cmdline" ] || continue
    cmd=$(tr '\0' ' ' < "$d/cmdline" 2>/dev/null)
    case "$cmd" in
    "sh $M/"*) echo "  $pid $cmd" ;;
    esac
done
echo "cpu_min=$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_min_freq) br=$(cat /sys/class/backlight/onyx_bl_br/brightness) ct=$(cat /sys/class/backlight/onyx_bl_ct/brightness) swap=$(cat /proc/sys/vm/swappiness)"
