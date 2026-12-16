#!/system/bin/sh
# Bluetooth audio codec control (BOOX Palma, split A2DP: SBC/AAC/aptX run in the DSP, LDAC/aptX HD in software).
#   btcodec.sh status
#   btcodec.sh apply                  (boot hook: re-applies the saved settings)
#   btcodec.sh codecs sbc,aac,ldac    (codecs offered to headsets; sbc is always kept: it is mandatory)
#   btcodec.sh codecs default         (back to the firmware list)
#   btcodec.sh aacvbr on|off          (AAC variable bit rate; "on" is what makes AAC selectable for modern headsets)
CONF=/data/adb/onyxepd.bt
DEF_CAP=sbc-aptx-aptxtws-aptxhd-aac-ldac
P_CAP=persist.vendor.qcom.bluetooth.a2dp_offload_cap
P_CAP2=persist.bluetooth.a2dp_offload.cap
P_VBR=persist.vendor.qcom.bluetooth.aac_vbr_ctl.enabled

getc() { sed -n "s/^$1=//p" "$CONF" 2>/dev/null | tail -1; }
setc() { grep -v "^$1=" "$CONF" 2>/dev/null > "$CONF.tmp"; echo "$1=$2" >> "$CONF.tmp"; mv "$CONF.tmp" "$CONF"; }

# put VALUE into property NAME; returns 0 when the value actually changed
setp() {
    [ "$(getprop "$1")" = "$2" ] && return 1
    setprop "$1" "$2"; return 0
}

restart_bt() {
    [ "$(settings get global bluetooth_on 2>/dev/null)" = 1 ] || return 0
    svc bluetooth disable; sleep 4; svc bluetooth enable
}

apply() {
    ch=0
    vbr=$(getc aacvbr); [ -z "$vbr" ] && vbr=on                       # default: on
    if [ "$vbr" = on ]; then setp "$P_VBR" true && ch=1; else setp "$P_VBR" false && ch=1; fi
    cod=$(getc codecs)
    if [ -n "$cod" ]; then
        cap=$(echo "$cod" | tr ',' '-')
        setp "$P_CAP" "$cap" && ch=1
        setp "$P_CAP2" "$cap" && ch=1
    fi
    [ "$ch" = 1 ] && { echo "btcodec: settings changed, restarting Bluetooth"; restart_bt; }
    return 0
}

case "$1" in
status)
    echo "codecs offered : $(getprop $P_CAP)"
    echo "aac vbr        : $(getprop $P_VBR)"
    echo "offload        : $(getprop persist.bluetooth.a2dp_offload.disabled) (disabled flag)"
    dumpsys bluetooth_manager 2>/dev/null | grep -E "Current Codec|A2DP .* State|^  Priority|Selectable" | head -20
    ;;
apply) apply ;;
codecs)
    [ -n "$2" ] || { echo "usage: btcodec.sh codecs sbc,aac,aptx,aptxtws,aptxhd,ldac | default"; exit 1; }
    if [ "$2" = default ]; then
        setc codecs ""; setp "$P_CAP" "$DEF_CAP" >/dev/null; setp "$P_CAP2" "$DEF_CAP" >/dev/null
        grep -v '^codecs=' "$CONF" > "$CONF.tmp" 2>/dev/null; mv "$CONF.tmp" "$CONF"
    else
        for c in $(echo "$2" | tr ',' ' '); do
            case "$c" in sbc|aac|aptx|aptxtws|aptxhd|aptxadaptive|ldac) ;; *) echo "unknown codec: $c"; exit 1 ;; esac
        done
        case ",$2," in *,sbc,*) L=$2 ;; *) L="sbc,$2" ;; esac
        setc codecs "$L"
    fi
    apply; echo "codecs: $(getprop $P_CAP)"
    ;;
aacvbr)
    case "$2" in on|off) setc aacvbr "$2"; apply; echo "aac vbr: $2" ;; *) echo "usage: btcodec.sh aacvbr on|off"; exit 1 ;; esac
    ;;
*) echo "usage: btcodec.sh status | apply | codecs <list|default> | aacvbr on|off"; exit 1 ;;
esac
