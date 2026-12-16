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

# lux -> "brightness warm"
bucket() {
    L=$1
    if   [ "$L" -lt 3 ];   then echo "3 16"
    elif [ "$L" -lt 10 ];  then echo "5 15"
    elif [ "$L" -lt 30 ];  then echo "8 13"
    elif [ "$L" -lt 90 ];  then echo "12 11"
    elif [ "$L" -lt 250 ]; then echo "16 9"
    elif [ "$L" -lt 800 ]; then echo "22 6"
    else                        echo "28 4"
    fi
}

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
        bias=$(cat "$BIASF" 2>/dev/null)
        case "$bias" in ''|*[!0-9-]*) bias=0 ;; esac
        nc=$((nc + bias))
        [ "$nc" -lt 0 ] && nc=0
        [ "$nc" -gt 24 ] && nc=24
        if [ "$nb $nc" = "$PEND" ]; then PENDN=$((PENDN + 1)); else PEND="$nb $nc"; PENDN=1; fi
        cb=$(cat "$BR" 2>/dev/null); cc=$(cat "$CT" 2>/dev/null)
        if [ -f "$MIXF" ]; then want="$nb $nc"; else want="$nb $cc"; fi
        if [ "$PENDN" -ge 2 ] && [ "$want" != "$cb $cc" ]; then
            echo "$nb" > "$BR" 2>/dev/null
            [ -f "$MIXF" ] && echo "$nc" > "$CT" 2>/dev/null
        fi
    fi
    sleep "$INTERVAL"
done

rm -f "$PIDF"
