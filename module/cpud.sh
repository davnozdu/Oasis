#!/system/bin/sh
# cpud.sh — dynamic CPU floor for the Palma.
#
#   screen off        -> floor OFF
#   screen on, loaded -> floor HIGH_ON
#   screen on, idle   -> floor LOW_ON
#   touch boost       -> floor MAXF (for ~1s after touch)

DPMS=/sys/class/drm/card0-DSI-1/dpms
EBCSLEEP=/sys/class/ebc/sleep
BL=/sys/class/backlight/onyx_bl_br/brightness
CONF=/data/adb/onyxepd.cpu
FLAG=/data/adb/onyxepd.cpud
PIDF=/data/adb/onyxepd.cpud.pid
MARK=/dev/.onyxepd.boost
MAXF=2016000
CPUSYS=/sys/devices/system/cpu
L=cpu0/cpufreq/scaling_min_freq
B=cpu4/cpufreq/scaling_min_freq
MP=/sys/module/msm_performance/parameters/cpu_min_freq

if [ -f "$PIDF" ]; then
    old=$(cat "$PIDF" 2>/dev/null)
    if [ -n "$old" ] && [ "$old" != "$$" ] && [ -d "/proc/$old" ]; then
        run=$(tr '\0' ' ' < "/proc/$old/cmdline" 2>/dev/null)
        case "$run" in
        *cpud.sh*) exit 0 ;;
        *) rm -f "$PIDF" ;;
        esac
    else
        rm -f "$PIDF"
    fi
fi
echo $$ > "$PIDF"

load_profile() {
    LOW_ON=614400; HIGH_ON=1056000; OFF=300000
    [ -f "$CONF" ] && . "$CONF"
    case "$LOW_ON$HIGH_ON$OFF" in *[!0-9]*) LOW_ON=614400; HIGH_ON=1056000; OFF=300000 ;; esac
}

screen_is_off() {
    if [ -r "$DPMS" ]; then
        [ "$(cat "$DPMS" 2>/dev/null)" != "On" ] && return 0
        return 1
    fi
    if [ -r "$EBCSLEEP" ]; then
        [ "$(cat "$EBCSLEEP" 2>/dev/null)" = "1" ] && return 0
        return 1
    fi
    [ "$(cat "$BL" 2>/dev/null)" = "0" ]
}

apply() {   # $1 floor for both clusters
    echo "0:$1 1:$1 2:$1 3:$1 4:$1 5:$1 6:$1 7:$1" > "$MP" 2>/dev/null
    [ "$(cat "$CPUSYS/$L" 2>/dev/null)" = "$1" ] || echo "$1" > "$CPUSYS/$L" 2>/dev/null
    [ "$(cat "$CPUSYS/$B" 2>/dev/null)" = "$1" ] || echo "$1" > "$CPUSYS/$B" 2>/dev/null
}

# Updates LP in the current shell (no subshell, so PREV_TOTAL/PREV_IDLE persist)
calc_load_pct() {
    read -r _ u n s i w q si st _ < /proc/stat
    st=${st:-0}
    idle=$((i + w)); total=$((u + n + s + i + w + q + si + st))
    if [ -n "$PREV_TOTAL" ]; then
        dtotal=$((total - PREV_TOTAL)); didle=$((idle - PREV_IDLE))
        if [ "$dtotal" -le 0 ]; then LP=0; else LP=$((100 * (dtotal - didle) / dtotal)); fi
    else
        LP=0
    fi
    PREV_TOTAL=$total; PREV_IDLE=$idle
}

PREV_TOTAL=""
PREV_IDLE=""
LP=0

while [ -f "$FLAG" ]; do
    load_profile
    boost=0
    if [ -f "$MARK" ]; then
        mt=$(stat -c %Y "$MARK" 2>/dev/null)
        [ -n "$mt" ] && [ $(( $(date +%s) - mt )) -le 1 ] && boost=1
    fi
    if [ "$boost" = "1" ]; then
        target=$MAXF
    elif screen_is_off; then
        target=$OFF
    else
        calc_load_pct
        if [ "$LP" -gt 45 ]; then target=$HIGH_ON; else target=$LOW_ON; fi
    fi
    apply "$target"
    sleep 1
done

rm -f "$PIDF"
echo "0:1305600 1:1305600 2:1305600 3:1305600 4:1401600 5:1401600 6:1401600 7:1401600" > "$MP" 2>/dev/null
echo 1305600 > "$CPUSYS/$L" 2>/dev/null
echo 1401600 > "$CPUSYS/$B" 2>/dev/null
