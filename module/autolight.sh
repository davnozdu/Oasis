#!/system/bin/sh
# autolight.sh — ambient-light driven frontlight for the Palma.

BR=/sys/class/backlight/onyx_bl_br/brightness
CT=/sys/class/backlight/onyx_bl_ct/brightness
DPMS=/sys/class/drm/card0-DSI-1/dpms
EBCSLEEP=/sys/class/ebc/sleep
FLAG=/data/adb/onyxepd.autolight
PIDF=/data/adb/onyxepd.autolight.pid
LUXF=/data/adb/onyxepd.lux
INTERVAL=${1:-6}

if [ -f "$PIDF" ]; then
    old=$(cat "$PIDF" 2>/dev/null)
    if [ -n "$old" ] && [ "$old" != "$$" ] && [ -d "/proc/$old" ]; then
        run=$(tr '\0' ' ' < "/proc/$old/cmdline" 2>/dev/null)
        case "$run" in
        *autolight.sh*) exit 0 ;;
        *) rm -f "$PIDF" ;;
        esac
    else
        rm -f "$PIDF"
    fi
fi
echo $$ > "$PIDF"

screen_is_off() {
    if [ -r "$DPMS" ]; then
        [ "$(cat "$DPMS" 2>/dev/null)" != "On" ] && return 0
        return 1
    fi
    if [ -r "$EBCSLEEP" ]; then
        [ "$(cat "$EBCSLEEP" 2>/dev/null)" = "1" ] && return 0
        return 1
    fi
    b=$(cat "$BR" 2>/dev/null)
    [ -z "$b" ] || [ "$b" = "0" ]
}

lux_now() {
    dumpsys sensorservice 2>/dev/null | awk '
        /: last [0-9]+ events/ { sec = ($0 ~ /Ambient Light/) }
        sec && /\(ts=/ { last = $0 }
        END { print last }' | sed -n 's/.*) \([0-9.]*\),.*/\1/p'
}

median5() { printf '%s\n' "$@" | sort -n | sed -n '3p'; }

# lux -> "brightness warm" (brightness 0..28, warm 0..24; higher warm = yellower)
# E-Ink is reflective: the frontlight matters most in dim rooms and fades out
# in bright light / sun, so brightness peaks around 100-250 lux and drops after.
bucket() {
    L=$1
    if   [ "$L" -lt 3 ];    then echo "2 20"
    elif [ "$L" -lt 10 ];   then echo "3 18"
    elif [ "$L" -lt 30 ];   then echo "6 15"
    elif [ "$L" -lt 100 ];  then echo "10 11"
    elif [ "$L" -lt 250 ];  then echo "12 8"
    elif [ "$L" -lt 500 ];  then echo "8 5"
    elif [ "$L" -lt 1000 ]; then echo "4 3"
    elif [ "$L" -lt 3000 ]; then echo "2 2"
    else                         echo "0 0"
    fi
}

# extra warmth by local time: night reading gets the yellowest light
time_warm() {
    h=$(date +%H); h=${h#0}; [ -z "$h" ] && h=0
    if   [ "$h" -ge 23 ] || [ "$h" -lt 6 ]; then echo 4
    elif [ "$h" -ge 21 ]; then echo 3
    elif [ "$h" -ge 19 ]; then echo 2
    elif [ "$h" -ge 6 ] && [ "$h" -lt 8 ]; then echo 1
    else echo 0; fi
}

# move $1 toward $2 by at most $3
approach() {
    d=$(( $2 - $1 ))
    if   [ "$d" -gt "$3" ]; then echo $(( $1 + $3 ))
    elif [ "$d" -lt -"$3" ]; then echo $(( $1 - $3 ))
    else echo "$2"; fi
}

IDLE=0
S1=0; S2=0; S3=0; S4=0; S5=0
PEND=""; PENDN=0; ZN=0
BIASF=/data/adb/onyxepd.ctbias
MIXF=/data/adb/onyxepd.ctmix

while [ -f "$FLAG" ]; do
    if screen_is_off; then
        sleep 5; continue
    fi
    L=$(lux_now); L=${L%%.*}
    case "$L" in ''|*[!0-9]*) L=0 ;; esac
    S5=$S4; S4=$S3; S3=$S2; S2=$S1; S1=$L
    M=$(median5 "$S1" "$S2" "$S3" "$S4" "$S5")
    echo "$M" > "$LUXF" 2>/dev/null
    if [ "${M:-0}" -eq 0 ]; then ZN=$((ZN + 1)); else ZN=0; fi
    if [ -n "$M" ] && { [ "$M" -gt 0 ] || [ "$ZN" -ge 3 ]; }; then
        set -- $(bucket "$M")
        nb=$1; nc=$2
        # time-of-day warmth only matters when the light is actually on
        [ "$nb" -gt 0 ] && nc=$((nc + $(time_warm)))
        bias=$(cat "$BIASF" 2>/dev/null)
        case "$bias" in ''|*[!0-9-]*) bias=0 ;; esac
        nc=$((nc + bias))
        [ "$nc" -lt 0 ] && nc=0
        [ "$nc" -gt 24 ] && nc=24
        if [ "$nb $nc" = "$PEND" ]; then PENDN=$((PENDN + 1)); else PEND="$nb $nc"; PENDN=1; fi
        cb=$(cat "$BR" 2>/dev/null); cc=$(cat "$CT" 2>/dev/null)
        case "$cb" in ''|*[!0-9]*) cb=$nb ;; esac
        case "$cc" in ''|*[!0-9]*) cc=$nc ;; esac
        if [ "$PENDN" -ge 2 ]; then
            # glide: max 2 brightness / 1 warmth step per tick, no sudden jumps
            ab=$(approach "$cb" "$nb" 2)
            ac=$(approach "$cc" "$nc" 1)
            [ "$ab" != "$cb" ] && echo "$ab" > "$BR" 2>/dev/null
            [ -f "$MIXF" ] && [ "$ac" != "$cc" ] && echo "$ac" > "$CT" 2>/dev/null
            if [ "$ab" = "$nb" ] && { [ ! -f "$MIXF" ] || [ "$ac" = "$nc" ]; }; then
                IDLE=$((IDLE + 1)); else IDLE=0; fi
        fi
    fi
    if [ "$IDLE" -ge 5 ]; then sleep $((INTERVAL * 3)); else sleep "$INTERVAL"; fi
done

rm -f "$PIDF"
