#!/system/bin/sh
# camcct.sh — one-shot ambient colour temperature from the rear camera.
# Prints "<kelvin> <luma>" and exits 0, or exits 1 when the frame is unusable
# (camera covered / too dark / camera busy). Opens the camera for ~1.5 s, no daemon.
#
# CCT fit (calibrated on screen white points 2700..8000 K, error < 3%):
#   mired = 189.99 + 169.32 * ln(neutral_r / neutral_b),  K = 1e6 / mired
SRC=${0%/*}/camprobe.jar
# /data/adb is root-only; the probe runs as uid 1000, so keep a readable copy
J=/data/local/tmp/camprobe.jar
[ -f "$SRC" ] || exit 1
cmp -s "$SRC" "$J" 2>/dev/null || { cp "$SRC" "$J" && chmod 644 "$J"; }
out=$(su 1000 -c "CLASSPATH=$J app_process /system/bin CamProbe" 2>/dev/null | tail -1)
echo "$out" | awk '
{
    if ($0 ~ /"error"/) exit 1
    if (!match($0, /"neutral":\[[0-9.]+,[0-9.]+,[0-9.]+\]/)) exit 1
    split(substr($0, RSTART + 11, RLENGTH - 12), n, ",")
    if (!match($0, /"y":[0-9.]+/)) exit 1
    y = substr($0, RSTART + 4, RLENGTH - 4) + 0
    if (n[1] <= 0 || n[3] <= 0) exit 1
    if (y < 35 || y > 235) exit 1          # covered / dark / blown out
    mired = 189.99 + 169.32 * log(n[1] / n[3])
    if (mired < 100) mired = 100
    printf "%d %d\n", 1000000 / mired, y
    ok = 1
}
END { exit ok ? 0 : 1 }'
