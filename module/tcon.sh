#!/system/bin/sh
# tcon.sh — TCON register tuning (A2 thresholds, filters) through the kernel's
# lfe5u_ctrl_send_cmd(ctrl, idx, data). Offsets are valid ONLY for the kernel below.
#
#   tcon.sh apply            write saved values (boot / after wake: sleep resets the TCON)
#   tcon.sh set <key> <0-255>   key: black|white|p1|p2 ; saves and applies
#   tcon.sh off              write firmware defaults and forget the config
#   tcon.sh status           saved config + live registers (dump_reg)
#
# Firmware defaults: white=255 black=0 p1=32 p2=32.  Tuned on Palma: black=192 (crisper text).
P=/sys/module/onyxepd/parameters
CONF=/data/adb/onyxepd.tcon
EXPECT="4.19.157-perf-g062d828d2705-dirty"
OFF_SEND=56d3f0     # lfe5u_ctrl_send_cmd
OFF_CTRL=469dd30    # g_lfe5u_ctrl (pointer)

idx_of() {
    case "$1" in
    white) echo a ;; black) echo b ;; p1) echo 8 ;; p2) echo 9 ;; *) return 1 ;;
    esac
}
default_of() {
    case "$1" in white) echo 255 ;; black) echo 0 ;; p1|p2) echo 32 ;; esac
}

send() {  # key value(decimal)
    [ "$(uname -r)" = "$EXPECT" ] || { echo "tcon: unsupported kernel $(uname -r)"; return 1; }
    [ -d "$P" ] || { echo "tcon: module not loaded"; return 1; }
    i=$(idx_of "$1") || { echo "tcon: bad key $1"; return 1; }
    case "$2" in ''|*[!0-9]*) echo "tcon: bad value $2"; return 1 ;; esac
    [ "$2" -le 255 ] || { echo "tcon: value > 255"; return 1; }
    echo "$OFF_CTRL" > "$P/peekq" 2>/dev/null || return 1
    ctrl=$(awk '{print $1}' "$P/ret")
    case "$ctrl" in
    0xffffff[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]) ;;
    *) echo "tcon: no ctrl pointer ($ctrl)"; return 1 ;;
    esac
    echo "$OFF_SEND ${ctrl#0x} $i $(printf %x "$2")" > "$P/call"
}

apply() {
    [ -s "$CONF" ] || return 0
    while IFS='=' read -r k v; do
        [ -n "$k" ] && send "$k" "$v"
    done < "$CONF"
}

case "$1" in
apply) apply ;;
set)
    idx_of "$2" >/dev/null || { echo "usage: tcon.sh set black|white|p1|p2 0-255"; exit 1; }
    send "$2" "$3" || exit 1
    grep -v "^$2=" "$CONF" 2>/dev/null > "$CONF.tmp"
    echo "$2=$3" >> "$CONF.tmp"; mv "$CONF.tmp" "$CONF"
    echo "tcon $2=$3 (saved)"
    ;;
off)
    for k in white black p1 p2; do send "$k" "$(default_of $k)"; done
    rm -f "$CONF"; echo "tcon: defaults written, config removed"
    ;;
status)
    echo "saved:"; [ -s "$CONF" ] && sed 's/^/  /' "$CONF" || echo "  (none)"
    cat /sys/class/ebc/dump_reg 2>/dev/null | grep -E "cmd\[0x(a|b|c|d)\]"
    ;;
*) echo "usage: tcon.sh {apply|set <black|white|p1|p2> <0-255>|off|status}" ;;
esac
