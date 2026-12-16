#!/system/bin/sh
# Bluetooth audio codec control (BOOX Palma). Codecs: aac, ldac, aptx, aptxhd, aptxtws, aptxadaptive (SBC is mandatory and always on).
#   btcodec.sh status
#   btcodec.sh set <codec> on|off     switch a codec on or off for every headset; takes effect after a reboot
#   btcodec.sh list                   "codec on|off" per line (used by the WebUI)
#   btcodec.sh aacvbr on|off          AAC variable bit rate ("on" is what makes AAC selectable for modern headsets)
#   btcodec.sh apply                  boot hook: AAC VBR property
# aptX, aptX HD, aptX TWS+ and aptX Adaptive are UNTESTED: no headset with aptX was available. Reports are welcome.
MODDIR=${0%/*}
CONF=/data/adb/onyxepd.bt
JNI="$MODDIR/system/lib64/libbluetooth_qti_jni.so"
ALL="aac ldac aptx aptxhd aptxtws aptxadaptive"
P_VBR=persist.vendor.qcom.bluetooth.aac_vbr_ctl.enabled

getc() { sed -n "s/^$1=//p" "$CONF" 2>/dev/null | tail -1; }
setc() { grep -v "^$1=" "$CONF" 2>/dev/null > "$CONF.tmp"; echo "$1=$2" >> "$CONF.tmp"; mv "$CONF.tmp" "$CONF"; }
is_off() { case " $(getc off) " in *" $1 "*) return 0 ;; esac; return 1; }

case "$1" in
apply)
    vbr=$(getc aacvbr); [ "$vbr" = off ] && v=false || v=true
    [ "$(getprop $P_VBR)" = "$v" ] || setprop $P_VBR "$v"
    ;;
list)
    for c in $ALL; do is_off "$c" && echo "$c off" || echo "$c on"; done
    ;;
status)
    for c in $ALL; do is_off "$c" && echo "$c: off" || echo "$c: on"; done
    echo "aac vbr: $(getprop $P_VBR)"
    [ -f "$JNI" ] || echo "(patch not installed: different firmware)"
    dumpsys bluetooth_manager 2>/dev/null | grep -E "Current Codec" | head -2
    ;;
set)
    case " $ALL " in *" $2 "*) ;; *) echo "usage: btcodec.sh set <$(echo $ALL | tr ' ' '|')> on|off"; exit 1 ;; esac
    case "$3" in on|off) ;; *) echo "usage: btcodec.sh set <codec> on|off"; exit 1 ;; esac
    [ -f "$JNI" ] || { echo "Bluetooth patch is not installed on this firmware"; exit 1; }
    new=""
    for c in $ALL; do
        if [ "$c" = "$2" ]; then [ "$3" = off ] && new="$new $c"; else is_off "$c" && new="$new $c"; fi
    done
    new=${new# }
    . "$MODDIR/btpatch.sh"
    cp "$JNI" "$JNI.new" && bt_set_disabled "$JNI.new" "$new" && mv "$JNI.new" "$JNI" || { rm -f "$JNI.new"; echo "failed, nothing changed"; exit 1; }
    chcon u:object_r:system_lib_file:s0 "$JNI" 2>/dev/null
    setc off "$new"
    echo "$2: $3 (off: ${new:-none}). Reboot to apply."
    ;;
aacvbr)
    case "$2" in on|off) setc aacvbr "$2"; sh "$0" apply; echo "aac vbr: $2 (restart Bluetooth)" ;; *) echo "usage: btcodec.sh aacvbr on|off"; exit 1 ;; esac
    ;;
*) echo "usage: btcodec.sh status | list | set <codec> on|off | aacvbr on|off | apply"; exit 1 ;;
esac
