#!/bin/sh
# Launcher for KUAL: detach the dashboard loop so it survives KUAL and
# the Kindle UI stopping. KUAL actions don't reliably handle compound
# shell commands, so all the detaching happens in here.
DIR="$(cd "$(dirname "$0")" && pwd)"
echo "$(date '+%Y-%m-%d %H:%M:%S') start.sh launching dashboard" >> "$DIR/dash.log"
setsid /bin/sh "$DIR/dash.sh" run >> "$DIR/dash.log" 2>&1 < /dev/null &
echo "$(date '+%Y-%m-%d %H:%M:%S') start.sh launched pid $!" >> "$DIR/dash.log"
