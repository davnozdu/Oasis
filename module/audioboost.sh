#!/system/bin/sh
# Headphone loudness. The stock media volume curve for headsets (incl. Bluetooth) is very steep:
# index 20% = -40 dB, 60% = -17 dB, only 100% = 0 dB, so music is quiet everywhere but at the very top.
# We replace the curve of AUDIO_STREAM_MUSIC / DEVICE_CATEGORY_HEADSET in a copy of the device's own audio_policy_volumes.xml.
#   audioboost.sh set 0|1|2|3   0 = stock, 1 = soft, 2 = default, 3 = loud (+6 dB at the top; may distort loud tracks)
#   audioboost.sh status
# Takes effect after a reboot (audioserver reads the file at start).
MODDIR=${0%/*}
CONF=/data/adb/onyxepd.bt
SRC=/vendor/etc/audio_policy_volumes.xml
DST="$MODDIR/system/vendor/etc/audio_policy_volumes.xml"

curve() {   # level -> points
    case "$1" in
    1) echo "1,-4500 20,-3000 60,-1200 100,0" ;;
    2) echo "1,-4000 20,-2600 60,-1000 100,300" ;;
    3) echo "1,-3500 20,-2200 60,-800 100,600" ;;
    esac
}

# audio_build SRC DST LEVEL : 0 on success (or level 0 = remove), 1 if the file is not as expected
audio_build() {
    _lv=$3
    [ "$_lv" = 0 ] && { rm -f "$2"; return 0; }
    _pts=$(curve "$_lv"); [ -n "$_pts" ] || return 1
    grep -q 'stream="AUDIO_STREAM_MUSIC" deviceCategory="DEVICE_CATEGORY_HEADSET"' "$1" 2>/dev/null || return 1
    mkdir -p "${2%/*}"
    awk -v pts="$_pts" '
        /stream="AUDIO_STREAM_MUSIC" deviceCategory="DEVICE_CATEGORY_HEADSET"/ && !done {
            print "    <volume stream=\"AUDIO_STREAM_MUSIC\" deviceCategory=\"DEVICE_CATEGORY_HEADSET\">"
            n = split(pts, a, " "); for (i = 1; i <= n; i++) print "        <point>" a[i] "</point>"
            print "    </volume>"; done = 1; skip = 1; next }
        skip { skip = 0; if ($0 ~ /ref="DEFAULT_MEDIA_VOLUME_CURVE"/) next }
        { print }' "$1" > "$2.tmp" && grep -q "<point>${_pts%% *}" "$2.tmp" 2>/dev/null || { rm -f "$2.tmp"; return 1; }
    mv "$2.tmp" "$2"
}

case "$1" in
set)
    case "$2" in 0|1|2|3) ;; *) echo "usage: audioboost.sh set 0|1|2|3"; exit 1 ;; esac
    audio_build "$SRC" "$DST" "$2" || { echo "failed: unexpected audio policy file"; exit 1; }
    chcon u:object_r:vendor_configs_file:s0 "$DST" 2>/dev/null
    grep -v '^audioboost=' "$CONF" 2>/dev/null > "$CONF.tmp"; echo "audioboost=$2" >> "$CONF.tmp"; mv "$CONF.tmp" "$CONF"
    echo "headphone loudness level $2. Reboot to apply." ;;
status)
    echo "level: $(sed -n 's/^audioboost=//p' "$CONF" 2>/dev/null | tail -1)"; [ -f "$DST" ] && echo "file installed" || echo "stock curve" ;;
esac
