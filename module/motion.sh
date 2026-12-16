#!/system/bin/sh
# motion.sh — is the reader in a hand? Prints "held" or "still" (exit 1 if the probe failed).
# Calibrated: on a table tilt~1.7deg jitter<0.025 m/s2; in a hand tilt>20deg jitter>0.09.
SRC=${0%/*}/camprobe.jar
J=/data/local/tmp/camprobe.jar        # /data/adb is root-only, the probe runs as uid 1000
[ -f "$SRC" ] || exit 1
cmp -s "$SRC" "$J" 2>/dev/null || { cp "$SRC" "$J" && chmod 644 "$J"; }
su 1000 -c "CLASSPATH=$J app_process /system/bin AccelProbe 700" 2>/dev/null | tail -1 | awk '
    match($0, /"tilt":[0-9.]+/)   { t = substr($0, RSTART + 7, RLENGTH - 7) + 0 }
    match($0, /"jitter":[0-9.]+/) { j = substr($0, RSTART + 9, RLENGTH - 9) + 0; ok = 1 }
    END { if (!ok) exit 1; print (t > 8 || j > 0.06) ? "held" : "still" }'
