#!/system/bin/sh
# Pin the EPD driver to the UI scheme (2) so SurfaceFlinger cannot trigger the
# slow full-flash (scheme 4). Runs while /data/adb/onyxepd.pin exists.
PINFLAG=/data/adb/onyxepd.pin
INTERVAL=${1:-1}

while [ -f "$PINFLAG" ]; do
    echo 2 > /sys/class/ebc/scheme 2>/dev/null
    sleep "$INTERVAL"
done
