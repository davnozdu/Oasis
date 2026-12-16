#!/system/bin/sh
# On-device byte patcher for the stock Bluetooth stack of the BOOX Palma (Android 11, QTI stack).
# Nothing proprietary is shipped: the module patches the user's OWN copy of the library at install time,
# after checking that the bytes are exactly the expected ones. A mismatch means "different firmware" -> no patch.

# rd FILE OFFSET COUNT -> lowercase hex of COUNT bytes
rd() { dd if="$1" bs=1 skip="$2" count="$3" 2>/dev/null | od -An -v -tx1 | tr -d ' \n'; }

# wr FILE OFFSET HEX
wr() {
    _f=$1; _o=$2; _h=$3
    while [ -n "$_h" ]; do
        _b=${_h%"${_h#??}"}; _h=${_h#??}
        printf "\\$(printf '%03o' "0x$_b")" | dd of="$_f" bs=1 seek="$_o" conv=notrunc 2>/dev/null
        _o=$((_o + 1))
    done
}

# bt_patch FILE OFFSET ORIGINAL_HEX NEW_HEX  (0 = patched or already patched, 1 = unexpected bytes)
bt_patch() {
    _n=$((${#3} / 2))
    _cur=$(rd "$1" "$2" "$_n")
    [ "$_cur" = "$4" ] && return 0
    [ "$_cur" = "$3" ] || { echo "btpatch: unexpected bytes at $2 ($_cur)"; return 1; }
    wr "$1" "$2" "$4"
    [ "$(rd "$1" "$2" "$_n")" = "$4" ]
}

Z32=0000000000000000000000000000000000000000000000000000000000000000

# bt_build_jni SRC DST : libbluetooth_qti_jni.so (Android 11, 491280 bytes)
#   SBC priority 7001 -> 1 (the QTI default makes SBC beat every other codec); other values and an explicit user choice are untouched.
bt_build_jni() {
    [ "$(wc -c < "$1" | tr -d ' ')" = 491280 ] || { echo "btpatch: jni size differs, firmware not supported"; return 1; }
    # the source must be the stock file apart from our own SBC patch: foreign patches (offload NOP, LDAC hook) are refused
    [ "$(rd "$1" 397220 4)" = 60033fd6 ] && [ "$(rd "$1" 206276 4)" = 1c030094 ] ||
        { echo "btpatch: jni is already modified by something else, refusing"; return 1; }
    cp "$1" "$2" || return 1
    bt_patch "$2" 127600 "$Z32" e82f40b9a8000035296b83521f00096b4100005420008052e02b00b94a500014 &&
    bt_patch "$2" 209840 e02b00b9 b0afff17 || { rm -f "$2"; return 1; }
}
