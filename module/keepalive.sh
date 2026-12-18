#!/system/bin/sh
# keepalive.sh — keeps screen-off playback alive on the Palma.
#
# The framework can interrupt screen-off playback:
#  1. Onyx's power manager holds "do not pause audio when the screen is locked" in a low-power-work timeout
#     that lives in MEMORY ONLY (onyx.action.pm.set.lowwork.audio.timeout). The boot hook asks for 10 h once;
#     when the window runs out — or the power manager process restarts — the next lock sends a media Pause.
#     We re-send it every 10 minutes.
#  2. BOOX's app-freeze feature (android.onyx.utils.ApplicationFreezeHelper) disables background apps, and it
#     freezes a playing app too (the guard log shows YouTube frozen 2 minutes after it was left in the
#     background). A frozen app is not paused, it is killed: playback dies and re-enabling it changes nothing.
#     While something is actually playing we watch that package and re-enable it fast.
#  3. Onyx disconnects Wi-Fi and Bluetooth when entering standby. Smart radios
#     preserves streaming sessions and transfers, then powers down idle radios.
# Every state change is logged to /data/adb/onyxepd.log, so a failed night leaves evidence instead of a guess.
LOG=/data/adb/onyxepd.log
PIDF=/data/adb/onyxepd.keepalive.pid
BUDGET=36000000          # 10 h, same window the boot hook asks for
REFRESH=600              # re-send the audio timeout every 10 min
SMART=/data/adb/onyxepd.smart_radios
WIFIOFF=/data/adb/onyxepd.smart_wifi_off
BTOFF=/data/adb/onyxepd.smart_bt_off
RADIOLOCK=onyxepd.radio_idle
WIFI_GRACE=90
BT_GRACE=60
RADIO_WINDOW=2147483647
MODDIR=${0%/*}
SHUTDOWNJAR=/data/local/tmp/onyxepd-shutdown.jar

log() { echo "$(date '+%F %T') keepalive: $*" >> "$LOG"; }

radio_policy() {
    for radio in wifi bluetooth; do
        timeout=$1
        if [ "$timeout" = native ]; then
            timeout=$(settings get system "low_work_${radio}_timeout_key" 2>/dev/null)
            case "$timeout" in
                -1|0) ;;
                ''|*[!0-9]*) timeout=-1 ;;
            esac
        fi
        am broadcast -a "onyx.action.pm.set.lowwork.$radio.timeout" --el args_timeout "$timeout" >/dev/null 2>&1
    done
}

restore_radios() {
    if [ -f "$WIFIOFF" ]; then
        svc wifi enable >/dev/null 2>&1 && { rm -f "$WIFIOFF"; log "Wi-Fi restored"; }
    fi
    if [ -f "$BTOFF" ]; then
        svc bluetooth enable >/dev/null 2>&1 && { rm -f "$BTOFF"; log "Bluetooth restored"; }
    fi
}

release_radio_lock() {
    [ "$RADIOLOCK_HELD" = 1 ] || return
    echo "$RADIOLOCK" > /sys/power/wake_unlock 2>/dev/null
    RADIOLOCK_HELD=0
}

nap() { sleep "$1" & wait $!; }

cleanup() {
    if [ "$SMART_ACTIVE" = 1 ]; then
        restore_radios
        radio_policy native
    fi
    release_radio_lock
    rm -f "$PIDF"
    exit 0
}

# Onyx's positive radio timeout is a switch checked only when entering standby.
# We defer that one-shot switch and handle inactivity ourselves, including when
# playback ends while the screen is already locked.
radio_tick() {
    if [ "$screen" = Awake ]; then
        restore_radios
        WIFI_LAST=$now
        BT_LAST=$now
    fi

    wifi=$(settings get global wifi_on 2>/dev/null)
    bt=$(dumpsys bluetooth_manager 2>/dev/null | sed -n 's/^  enabled: //p' | head -1)
    bytes=$(awk '/wlan0:/ {printf "%.0f\n", $2+$10; exit}' /proc/net/dev 2>/dev/null)
    case "$bytes" in
        ''|*[!0-9]*) ;;
        *)
            if [ "$WIFI_BYTES" -gt 0 ] && [ "$bytes" -ge "$WIFI_BYTES" ] &&
               [ $((bytes - WIFI_BYTES)) -ge 16384 ]; then
                WIFI_LAST=$now
                [ -n "$pkg" ] && STREAMING=1
            fi
            WIFI_BYTES=$bytes
            ;;
    esac

    # YouTube downloads ahead in bursts. A live media session is sufficient to
    # keep its connection; other players qualify after meaningful Wi-Fi traffic.
    case "$pkg" in
        *youtube*|*spotify*|*soundcloud*|*twitch*|*netflix*|*deezer*) STREAMING=1 ;;
    esac
    [ -n "$pkg" ] && [ "$STREAMING" = 1 ] && WIFI_LAST=$now

    if [ "$bt" = true ] && { [ -n "$pkg" ] || printf '%s\n' "$power" | grep -Eq "'Audio(Mix|Offload)'"; }; then
        if dumpsys audio 2>/dev/null | sed -n '/^- STREAM_MUSIC:/,/^- STREAM_[A-Z]/p' |
            grep -Ei 'Devices:.*(bt_|bluetooth|ble_)' >/dev/null; then
            BT_LAST=$now
        fi
    fi

    if [ "$screen" = Dozing ] || [ "$screen" = Asleep ]; then
        if [ "$wifi" = 1 ] && [ $((now - WIFI_LAST)) -ge "$WIFI_GRACE" ]; then
            touch "$WIFIOFF"
            if svc wifi disable >/dev/null 2>&1; then
                log "Wi-Fi off after inactivity"
                wifi=0
            else
                rm -f "$WIFIOFF"
            fi
        fi
        if [ "$bt" = true ] && [ $((now - BT_LAST)) -ge "$BT_GRACE" ]; then
            touch "$BTOFF"
            if svc bluetooth disable >/dev/null 2>&1; then
                log "Bluetooth off after inactivity"
                bt=false
            else
                rm -f "$BTOFF"
            fi
        fi
    fi

    # A short, expiring lock lets the inactivity check finish even when Android
    # drops its last audio wakelock. Release it once both radios are off.
    if [ "$wifi" = 1 ] || [ "$bt" = true ]; then
        echo "$RADIOLOCK 15000000000" > /sys/power/wake_lock 2>/dev/null && RADIOLOCK_HELD=1
    else
        release_radio_lock
    fi
}

# Preserve the user's native shutdown interval. During locked playback move
# the existing BOOX alarm forward; after playback ends re-arm it once more.
shutdown_tick() {
    if [ "$screen" = Awake ]; then
        SHUTDOWN_HELD=0
        SHUTDOWN_LAST=0
        return
    fi
    case "$screen" in Dozing|Asleep) ;; *) return ;; esac

    active=0
    if [ -n "$pkg" ] || printf '%s\n' "$power" | grep -Eq "'Audio(Mix|Offload)'"; then
        active=1
    fi
    [ "$active" = 1 ] || [ "$SHUTDOWN_HELD" = 1 ] || return
    shutdown_delay=$(settings get system auto_poweroff_timeout 2>/dev/null)
    case "$shutdown_delay" in ''|*[!0-9]*) return ;; esac
    [ "$shutdown_delay" -gt 0 ] && [ "$shutdown_delay" -lt 2147483647 ] || return

    # Refresh no later than one third of the configured timeout (at most once
    # every 30 seconds in the usual 30-minute configuration).
    interval=$((shutdown_delay / 3000))
    [ "$interval" -gt 30 ] && interval=30
    if [ "$active" = 1 ] && [ "$SHUTDOWN_HELD" = 1 ] &&
       [ $((now - SHUTDOWN_LAST)) -lt "$interval" ]; then
        return
    fi
    cmp -s "$MODDIR/camprobe.jar" "$SHUTDOWNJAR" 2>/dev/null ||
        { cp "$MODDIR/camprobe.jar" "$SHUTDOWNJAR" && chmod 644 "$SHUTDOWNJAR"; } || return
    result=$(su 1000 -c "CLASSPATH=$SHUTDOWNJAR app_process /system/bin ShutdownAlarm $shutdown_delay" 2>/dev/null)
    if [ "$result" = deferred ]; then
        if [ "$active" != "$SHUTDOWN_HELD" ]; then
            [ "$active" = 1 ] && log "auto shutdown postponed during playback" ||
                log "playback ended; auto shutdown timer restarted (${shutdown_delay}ms)"
        fi
        SHUTDOWN_HELD=$active
        SHUTDOWN_LAST=$now
    fi
}

# single instance, with a pid file that cannot be inherited by a recycled pid
if [ -f "$PIDF" ]; then
    old=$(cat "$PIDF" 2>/dev/null)
    if [ -n "$old" ] && [ "$old" != "$$" ] && [ -d "/proc/$old" ]; then
        case "$(tr '\0' ' ' < "/proc/$old/cmdline" 2>/dev/null)" in
        *keepalive.sh*) exit 0 ;;
        esac
    fi
    rm -f "$PIDF"
fi
echo $$ > "$PIDF"
trap cleanup TERM INT HUP

[ -f "$LOG" ] && [ "$(wc -c < "$LOG" 2>/dev/null)" -gt 524288 ] && { tail -c 262144 "$LOG" > "$LOG.tmp" 2>/dev/null && mv "$LOG.tmp" "$LOG"; }
log "started (audio window ${BUDGET}ms, refresh ${REFRESH}s)"

LASTTO=0
PLAYPKG=""
SMART_ACTIVE=0
RADIOLOCK_HELD=0
RADIO_LAST=0
WIFI_BYTES=0
STREAMING=0
WIFI_LAST=$(date +%s)
BT_LAST=$WIFI_LAST
SHUTDOWN_HELD=0
SHUTDOWN_LAST=0
while :; do
    now=$(date +%s)
    if [ $((now - LASTTO)) -ge "$REFRESH" ]; then
        audio_timeout=$(settings get system low_work_audio_timeout_key 2>/dev/null)
        case "$audio_timeout" in
            ''|*[!0-9]*) audio_timeout=$BUDGET ;;
        esac
        [ "$audio_timeout" -gt 0 ] || audio_timeout=$BUDGET
        am broadcast -a onyx.action.pm.set.lowwork.audio.timeout --el args_timeout "$audio_timeout" >/dev/null 2>&1
        LASTTO=$now
    fi
    # re-assert after boot: written by service.sh too, but the settings provider can still be late there
    fg=$(settings get global freeze_inactive_detect_include_foreground_service 2>/dev/null)
    [ "$fg" = "1" ] || settings put global freeze_inactive_detect_include_foreground_service 1 2>/dev/null

    pkg=$(dumpsys media_session 2>/dev/null | awk '
        /^[[:space:]]*package=/ { p = $0; sub(/.*package=/, "", p); sub(/[ ,].*/, "", p) }
        /state=PlaybackState \{state=3[,}]/ { print p; exit }')
    if [ "$pkg" != "$PLAYPKG" ]; then
        if [ -n "$pkg" ]; then log "playing: $pkg"; else log "not playing${PLAYPKG:+ (was $PLAYPKG)}"; fi
        STREAMING=0
        PLAYPKG=$pkg
    fi
    if [ -n "$pkg" ] && pm list packages -d 2>/dev/null | grep -qx "package:$pkg"; then
        pm enable "$pkg" >/dev/null 2>&1 && log "$pkg was frozen while playing (freeze feature) — enabled again; playback itself is killed by the freeze, so this only stops the next freeze"
    fi
    power=$(dumpsys power 2>/dev/null | grep -E "^ *mWakefulness=|'Audio(Mix|Offload)'|Onyx pm \[")
    screen=$(printf '%s\n' "$power" | sed -n 's/^ *mWakefulness=//p' | head -1)
    shutdown_tick
    if [ -f "$SMART" ]; then
        if [ "$SMART_ACTIVE" = 0 ] || [ $((now - RADIO_LAST)) -ge 60 ] ||
           ! printf '%s\n' "$power" | grep -Fq "wifi timeout=$RADIO_WINDOW, bluetooth timeout=$RADIO_WINDOW"; then
            radio_policy "$RADIO_WINDOW"
            RADIO_LAST=$now
            SMART_ACTIVE=1
        fi
        radio_tick
        nap 5
    else
        if [ "$SMART_ACTIVE" = 1 ]; then
            restore_radios
            radio_policy native
            release_radio_lock
            SMART_ACTIVE=0
        fi
        nap 30
    fi
done
