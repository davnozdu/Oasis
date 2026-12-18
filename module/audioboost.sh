#!/system/bin/sh
# Headphone loudness. The stock media volume curve for headsets (incl. Bluetooth) is very steep:
# index 20% = -40 dB, 60% = -17 dB, only 100% = 0 dB, so music is quiet everywhere but at the very top.
# We replace the curve of AUDIO_STREAM_MUSIC / DEVICE_CATEGORY_HEADSET in a copy of the device's own audio_policy_volumes.xml.
#   audioboost.sh set 0|1|2|3   0 = stock, 1 = soft, 2 = default, 3 = loud (+6 dB at the top; may distort loud tracks)
#   audioboost.sh status
# Takes effect after a reboot (audioserver reads the file at start).
#
# NEVER build from /vendor/etc/audio_policy_volumes.xml once the module is installed: that path IS our own
# overlay, so a second run duplicates the block, leaves orphan <point> lines and makes the file invalid XML.
# audioserver then reports STREAM_MUSIC max volume 0, and every Bluetooth start dies in Avrcp_ext.<init>
# with java.lang.ArithmeticException: divide by zero (127 / 0) — a "Bluetooth crash loop" that is really an
# audio policy fault. The pristine copy is kept in /data/adb/onyxepd.volumes.stock.
MODDIR=${0%/*}
CONF=/data/adb/onyxepd.bt
SRC=/vendor/etc/audio_policy_volumes.xml
STOCK=/data/adb/onyxepd.volumes.stock
DST="$MODDIR/system/vendor/etc/audio_policy_volumes.xml"

curve() {   # level -> points
    case "$1" in
    1) echo "1,-4500 20,-3000 60,-1200 100,0" ;;
    2) echo "1,-4000 20,-2600 60,-1000 100,300" ;;
    3) echo "1,-3500 20,-2200 60,-800 100,600" ;;
    esac
}

# pristine -> echoes a trustworthy stock source path (returns 1 if the file is not the expected stock one)
pristine() {
    if [ -s "$STOCK" ]; then echo "$STOCK"; return 0; fi
    [ -f "$SRC" ] || return 1
    # stock = the headset music curve is a one-line ref="DEFAULT_MEDIA_VOLUME_CURVE" entry, not a point list
    awk '
        /stream="AUDIO_STREAM_MUSIC" deviceCategory="DEVICE_CATEGORY_HEADSET"/ { h = 1; next }
        h && /ref="DEFAULT_MEDIA_VOLUME_CURVE"/ { ok = 1; exit }
        h && (/<point>/ || /<\/volume>/)      { exit }
        END { exit ok ? 0 : 1 }' "$SRC" || return 1
    cp "$SRC" "$STOCK" 2>/dev/null || return 1
    echo "$STOCK"
}

# volume_ok FILE SRC : 0 when every <volume> is closed, no <point> sits outside a volume block, and the
# number of volumes did not change (self-closing <volume .../> entries are the majority in a stock file)
volume_ok() {
    awk '
        /<volume /   { if (open) bad = 1; open = 1 }
        /\/>[ ]*$/   { open = 0 }
        /<\/volume>/ { if (!open) bad = 1; open = 0 }
        /<point>/    { if (!open) bad = 1 }
        END { exit (bad || open) }' "$1" && [ "$(grep -c '<volume ' "$1")" = "$(grep -c '<volume ' "$2")" ]
}

# audio_build SRC DST LEVEL : 0 on success (or level 0 = remove), 1 if the file is not as expected
audio_build() {
    _lv=$3
    [ "$_lv" = 0 ] && { umount "$(dirname "$2")/audio_policy_volumes.xml" 2>/dev/null; rm -f "$2"; return 0; }
    _pts=$(curve "$_lv"); [ -n "$_pts" ] || return 1
    grep -q 'stream="AUDIO_STREAM_MUSIC" deviceCategory="DEVICE_CATEGORY_HEADSET"' "$1" 2>/dev/null || return 1
    mkdir -p "${2%/*}"
    awk -v pts="$_pts" '
        /stream="AUDIO_STREAM_MUSIC" deviceCategory="DEVICE_CATEGORY_HEADSET"/ && !done {
            print "    <volume stream=\"AUDIO_STREAM_MUSIC\" deviceCategory=\"DEVICE_CATEGORY_HEADSET\">"
            n = split(pts, a, " "); for (i = 1; i <= n; i++) print "        <point>" a[i] "</point>"
            print "    </volume>"; done = 1; skip = 1; next }
        skip { skip = 0; if ($0 ~ /ref="DEFAULT_MEDIA_VOLUME_CURVE"/) next }
        { print }' "$1" > "$2.tmp" || { rm -f "$2.tmp"; return 1; }
    # the source is pristine, so the result must be valid: one headset block, balanced tags, exactly 4 points more
    _sp=$(grep -c '<point>' "$1" 2>/dev/null); _np=$(grep -c '<point>' "$2.tmp" 2>/dev/null)
    { grep -q "<point>${_pts%% *}</point>" "$2.tmp" &&
      [ "$(grep -c 'stream="AUDIO_STREAM_MUSIC" deviceCategory="DEVICE_CATEGORY_HEADSET"' "$2.tmp")" = 1 ] &&
      [ "$_np" = "$((_sp + 4))" ] && volume_ok "$2.tmp" "$1"; } || { rm -f "$2.tmp"; echo "failed: generated file did not validate"; return 1; }
    mv "$2.tmp" "$2"
}

# CLI only when executed, not when sourced by customize.sh (an unguarded `exit` there aborted the installer)
if [ "${0##*/}" = audioboost.sh ]; then
case "$1" in
set)
    case "$2" in 0|1|2|3) ;; *) echo "usage: audioboost.sh set 0|1|2|3"; exit 1 ;; esac
    ASRC=$(pristine); [ "$2" = 0 ] || [ -n "$ASRC" ] || { echo "failed: no pristine copy of $SRC (remove the module overlay first)"; exit 1; }
    audio_build "${ASRC:-$SRC}" "$DST" "$2" || { echo "failed: unexpected audio policy file"; exit 1; }
    [ "$2" = 0 ] || chcon u:object_r:vendor_configs_file:s0 "$DST" 2>/dev/null
    grep -v '^audioboost=' "$CONF" 2>/dev/null > "$CONF.tmp"; echo "audioboost=$2" >> "$CONF.tmp"; mv "$CONF.tmp" "$CONF"
    echo "headphone loudness level $2. Reboot to apply." ;;
status)
    echo "level: $(sed -n 's/^audioboost=//p' "$CONF" 2>/dev/null | tail -1)"
    [ -f "$DST" ] && echo "file installed" || echo "stock curve"
    [ -s "$STOCK" ] && echo "pristine copy kept: $STOCK" ;;
*)
    echo "usage: audioboost.sh set 0|1|2|3 | status"; exit 1 ;;
esac
fi
