#!/system/bin/sh
# boostd.sh — touch boost for the CPU floor.
#
# Listens only to the touchscreen input device (fts_ts) and stamps a marker file
# in tmpfs (/dev/.onyxepd.boost) to avoid flash writes on /data.

MARK=/dev/.onyxepd.boost
FLAG=/data/adb/onyxepd.boost.on
PIDF=/data/adb/onyxepd.boost.pid

if [ -f "$PIDF" ]; then
    old=$(cat "$PIDF" 2>/dev/null)
    if [ -n "$old" ] && [ "$old" != "$$" ] && [ -d "/proc/$old" ]; then
        run=$(tr '\0' ' ' < "/proc/$old/cmdline" 2>/dev/null)
        case "$run" in
        *boostd.sh*) exit 0 ;;
        *) rm -f "$PIDF" ;;
        esac
    else
        rm -f "$PIDF"
    fi
fi
echo $$ > "$PIDF"

# Find the touchscreen input device (fts_ts); fall back to all devices if absent
TS_DEV=""
for ev in /sys/class/input/event*; do
    [ -r "$ev/device/name" ] || continue
    case "$(cat "$ev/device/name" 2>/dev/null)" in
    *fts_ts*|*touch*|*goodix*|*focaltech*)
        TS_DEV="/dev/input/${ev##*/}"
        break
        ;;
    esac
done

trap 'rm -f "$PIDF" "$MARK"; exit 0' TERM INT EXIT

: > "$MARK"

if [ -n "$TS_DEV" ] && [ -c "$TS_DEV" ]; then
    getevent -q "$TS_DEV" 2>/dev/null
else
    getevent -q 2>/dev/null
fi | while [ -f "$FLAG" ]; do
    read -r _line || break
    : > "$MARK"
done

rm -f "$PIDF" "$MARK"
