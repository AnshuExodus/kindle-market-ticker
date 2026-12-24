#!/bin/sh
# Market ticker dashboard for a jailbroken Kindle basic (800x600).
# POSIX sh only (busybox). Modes:
#   dash.sh once   fetch + draw once, leave the Kindle UI alone (test this first)
#   dash.sh run    dashboard loop: wake -> wifi -> fetch -> draw -> wifi off -> suspend
#   dash.sh stop   stop the loop and bring the Kindle UI back
export PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin

DIR="$(cd "$(dirname "$0")" && pwd)"
. "$DIR/config.sh"
IMG="$DIR/ticker.png"
TMP="$DIR/ticker.tmp.png"
LOG="$DIR/dash.log"
PIDFILE="$DIR/dash.pid"

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOG"; }

wifi_on() {
    lipc-set-prop com.lab126.cmd wirelessEnable 1 2>/dev/null
    i=0
    while [ $i -lt 40 ]; do
        state="$(lipc-get-prop com.lab126.wifid cmState 2>/dev/null)"
        [ "$state" = "CONNECTED" ] && return 0
        sleep 1; i=$((i + 1))
    done
    log "wifi did not connect (state=$state)"
    return 1
}

wifi_off() { lipc-set-prop com.lab126.cmd wirelessEnable 0 2>/dev/null; }

fetch() {
    # Cache-buster so no proxy/CDN hands us a stale image.
    if curl -fsSL --max-time 30 -o "$TMP" "$IMAGE_URL?t=$(date +%s)" 2>>"$LOG"; then
        # Sanity: PNG magic bytes and a plausible size.
        magic="$(head -c 4 "$TMP" | od -An -tx1 | tr -d ' \n')"
        size="$(wc -c < "$TMP")"
        if [ "$magic" = "89504e47" ] && [ "$size" -gt 3000 ]; then
            mv "$TMP" "$IMG"
            return 0
        fi
        log "downloaded file looks wrong (magic=$magic size=$size), keeping old image"
    else
        log "fetch failed, keeping old image"
    fi
    rm -f "$TMP"
    return 1
}

draw() {
    [ -f "$IMG" ] || return 1
    # Skip the redraw if the image is byte-identical to what's on screen.
    new_hash="$(md5sum "$IMG" | cut -d' ' -f1)"
    if [ "$new_hash" = "$(cat "$DIR/.last_hash" 2>/dev/null)" ]; then
        log "image unchanged, skipping redraw"
        return 0
    fi
    echo "$new_hash" > "$DIR/.last_hash"
    if command -v fbink >/dev/null 2>&1; then
        fbink -k -f -W GC16 -g file="$IMG" 2>>"$LOG"
    else
        eips -f -g "$IMG" 2>>"$LOG"   # -f = full update, clears ghosting
    fi
}

battery() { lipc-get-prop com.lab126.powerd battLevel 2>/dev/null; }

# Seconds until the next refresh slot. Slots IST: 09:15 + every 30 min
# until 15:45, Mon-Fri. Pure epoch arithmetic (busybox date -d is limited);
# IST = UTC+5:30, no DST, so this is exact.
next_wake_secs() {
    now="$(date +%s)"
    ist=$((now + 19800))
    day=$((ist / 86400))                 # days since epoch, IST
    secs_today=$((ist % 86400))
    dow=$(((day + 4) % 7))               # 0=Sun .. 6=Sat (epoch was Thu)
    first=$((9 * 3600 + 15 * 60))        # 09:15
    last=$((15 * 3600 + 45 * 60))        # 15:45

    if [ "$dow" -ge 1 ] && [ "$dow" -le 5 ]; then
        if [ "$secs_today" -lt "$first" ]; then
            echo $((first - secs_today)); return
        fi
        if [ "$secs_today" -le "$last" ]; then
            # Next 30-min slot after now, anchored at 09:15.
            elapsed=$((secs_today - first))
            echo $((1800 - elapsed % 1800)); return
        fi
    fi
    # After close or weekend: sleep until next weekday 09:15.
    days_ahead=1
    while :; do
        ndow=$(((dow + days_ahead) % 7))
        [ "$ndow" -ge 1 ] && [ "$ndow" -le 5 ] && break
        days_ahead=$((days_ahead + 1))
    done
    echo $((days_ahead * 86400 - secs_today + first))
}

suspend_for() {
    secs="$1"
    log "suspending for ${secs}s"
    # Set the RTC wake alarm. Which node works varies by model; try both.
    for rtc in /dev/rtc1 /dev/rtc0; do
        if [ -e "$rtc" ] && command -v rtcwake >/dev/null 2>&1; then
            rtcwake -d "$rtc" -m no -s "$secs" 2>>"$LOG" && break
        fi
    done
    for node in /sys/class/rtc/rtc1/wakealarm /sys/class/rtc/rtc0/wakealarm; do
        if [ -w "$node" ]; then
            echo 0 > "$node" 2>/dev/null
            echo $(( $(date +%s) + secs )) > "$node" 2>/dev/null && break
        fi
    done
    start="$(date +%s)"
    echo mem > /sys/power/state 2>>"$LOG"
    slept=$(( $(date +%s) - start ))
    log "woke after ${slept}s"
    if [ "$slept" -lt 60 ] && [ "$secs" -gt 120 ]; then
        # Suspend was refused or something woke us immediately.
        # Wait out the rest awake in chunks rather than hot-looping.
        log "suspend returned early; waiting awake"
        remaining=$((secs - slept))
        while [ "$remaining" -gt 0 ]; do
            chunk=60; [ "$remaining" -lt 60 ] && chunk="$remaining"
            sleep "$chunk"; remaining=$((remaining - chunk))
        done
    fi
}

stop_gui() {
    # Stop the parts of the Kindle UI that would paint over the dashboard.
    # Do NOT stop framework/powerd/lab126: wifi and power break without them.
    for svc in lab126_gui otaupd phd tmd x todo mcsd; do
        stop "$svc" 2>/dev/null
    done
    lipc-set-prop com.lab126.powerd preventScreenSaver 1 2>/dev/null
}

start_gui() {
    lipc-set-prop com.lab126.powerd preventScreenSaver 0 2>/dev/null
    for svc in lab126_gui x todo mcsd phd tmd otaupd; do
        start "$svc" 2>/dev/null
    done
}

update() {
    if wifi_on; then
        fetch
        wifi_off
    else
        wifi_off
    fi
    draw
}

case "$1" in
    once)
        update
        ;;
    run)
        if [ -f "$PIDFILE" ] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null; then
            log "already running"; exit 0
        fi
        log "dashboard loop starting (pid $$)"
        echo $$ > "$PIDFILE"
        trap 'rm -f "$PIDFILE"; start_gui; exit 0' TERM INT
        stop_gui
        while :; do
            batt="$(battery)"
            log "cycle start, battery=${batt}%"
            if [ -n "$batt" ] && [ "$batt" -lt 8 ]; then
                log "battery low (${batt}%), exiting dashboard"
                eips 2 35 "Market ticker: battery low, plug in" 2>/dev/null
                break
            fi
            update
            suspend_for "$(next_wake_secs)"
        done
        rm -f "$PIDFILE"
        start_gui
        ;;
    stop)
        if [ -f "$PIDFILE" ]; then
            kill "$(cat "$PIDFILE")" 2>/dev/null
            sleep 2
        fi
        start_gui
        ;;
    *)
        echo "usage: $0 once|run|stop" >&2; exit 1
        ;;
esac
