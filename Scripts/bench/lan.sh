#!/bin/bash
# lan.sh [SECONDS]: IC-9700 over Icom LAN with --auto-reconnect on TCP 4533; polls f / m
# every 2 s and logs each answer with a timestamp to $BENCH_LOG_DIR/lanloop.log.
# Needs ICOM_LAN_HOST, ICOM_LAN_USER and ICOM_LAN_PASSWORD in the environment (never commit them).
set -u
: "${ICOM_LAN_HOST:?set ICOM_LAN_HOST}" "${ICOM_LAN_USER:?set ICOM_LAN_USER}" "${ICOM_LAN_PASSWORD:?set ICOM_LAN_PASSWORD}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
DIR="${BENCH_LOG_DIR:-/tmp/bench-v170}"; mkdir -p "$DIR"
N=${1:-480}
"$ROOT/Tools/SwiftRigControlTools/.build/debug/RigctldEmulator" -r IC-9700 -l "$ICOM_LAN_HOST" --auto-reconnect -p 4533 \
  > "$DIR/lanbridge.log" 2>&1 &
PID=$!
for i in $(seq 1 40); do nc -z localhost 4533 2>/dev/null && break; sleep 0.5; done
END=$(( $(date +%s) + N ))
while [ $(date +%s) -lt $END ]; do
  F=$(printf "f\n" | nc -w 3 localhost 4533 | tr "\n" " "); M=$(printf "m\n" | nc -w 3 localhost 4533 | tr "\n" " ")
  echo "$(date +%H:%M:%S) f=[$F] m=[$M]"
  sleep 2
done > "$DIR/lanloop.log" 2>&1
kill -INT $PID; wait $PID 2>/dev/null
echo done >> "$DIR/lanloop.log"
tail -5 "$DIR/lanloop.log"
