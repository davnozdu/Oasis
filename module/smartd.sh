#!/system/bin/sh
# smartd.sh — smart refresh profile by app group (reader / news / social / video), no polling.
#
# Sleeps in a blocking getevent (touchscreen + keys; zero CPU idle / screen off). On input, at most once per 3 s
# (plus one re-check after 4 s) it asks which app is on screen and whether audio is playing, then applies the
# group's turbo + gcInterval through the OEC service. The config is re-read every time: edits apply live.
# Never writes /data except the log line on a change.
#
# usage: smartd.sh        daemon (started by ctl.sh smart on)
#        smartd.sh once   evaluate once, print the decision, exit
MODDIR=${0%/*}
FLAG=/data/adb/onyxepd.smart.on
CONF=/data/adb/onyxepd.smart
HOLD=/data/adb/onyxepd.smart.hold
PIDF=/data/adb/onyxepd.smart.pid
LOG=/data/adb/onyxepd.log

# config lines:  profile <name> <turbo> <gc>      app <package> <group> [video]
default_conf() {
cat <<'EOT'
profile reader 1 30
profile news 3 60
profile social 4 120
profile video 6 999
profile default 3 120
app com.flyersoft.moonreaderp reader
app org.telegram.messenger social video
EOT
}
[ -s "$CONF" ] || default_conf > "$CONF"

CUR=""
apply_profile() {  # name why
    while read -r kind n t g _; do
        [ "$kind" = profile ] && [ "$n" = "$1" ] && break
        t=""
    done < "$CONF"
    [ -n "$t" ] || { t=3; g=120; }
    [ "$CUR" = "$t/$g" ] && return
    service call oec_service 42 i32 "$t" i32 1 >/dev/null 2>&1
    service call oec_service 46 i32 "$g" i32 1 >/dev/null 2>&1
    CUR="$t/$g"
    echo "$(date '+%F %T') smart: $1 turbo=$t gc=$g ($2)" >> "$LOG"
    [ "$ONCE" = 1 ] && echo "decision: $1 turbo=$t gc=$g ($2)"
}

evaluate() {
    pkg=$(dumpsys activity activities 2>/dev/null | grep -m1 mResumedActivity | sed 's/.* u0 \([^/ ]*\).*/\1/')
    group=default; vid=""
    while read -r kind a b c; do
        [ "$kind" = app ] && [ "$a" = "$pkg" ] && { group=$b; vid=$c; break; }
    done < "$CONF"
    why="$pkg"
    if [ -f "$HOLD" ]; then
        read -r hg hp < "$HOLD"
        if [ "$hp" = "$pkg" ]; then group=$hg; why="$pkg, held"; vid=""
        else rm -f "$HOLD"; fi
    fi
    if [ "$vid" = video ]; then
        n=$(dumpsys audio 2>/dev/null | grep -c 'state:started')
        [ "$n" -gt 0 ] && { group=video; why="$pkg, audio playing"; }
    fi
    apply_profile "$group" "$why"
}

if [ "$1" = once ]; then ONCE=1; evaluate; exit 0; fi

if [ -f "$PIDF" ]; then
    old=$(cat "$PIDF" 2>/dev/null)
    if [ -n "$old" ] && [ "$old" != "$$" ] && [ -d "/proc/$old" ]; then
        case "$(tr '\0' ' ' < "/proc/$old/cmdline" 2>/dev/null)" in *smartd.sh*) exit 0 ;; esac
    fi
fi
echo $$ > "$PIDF"
cleanup() { [ "$(cat "$PIDF" 2>/dev/null)" = "$$" ] && rm -f "$PIDF"; }
trap 'cleanup; exit 0' TERM INT

NEXT=0
getevent -q 2>/dev/null | while [ -f "$FLAG" ]; do
    read -r _line || break
    if [ "$SECONDS" -ge "$NEXT" ]; then
        NEXT=$((SECONDS + 3))
        evaluate
        ( sleep 4; [ -f "$FLAG" ] && evaluate ) &
    fi
done

cleanup
