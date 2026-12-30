#!/bin/bash
# br.sh MODEL PORT BAUD [bridge args] -- cmd ...
# Runs the RigctldEmulator bridge on TCP 4533 with --trace, sends each rigctld command with nc,
# and prints the wire (TX / RX) per command, then the close. 4533, not 4532: the owner's app
# (QTC Link) may hold 4532 on the bench Mac. Receive-only unless you send a keying command.
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TOOLS="$ROOT/Tools/SwiftRigControlTools"
LOG="${BENCH_LOG_DIR:-/tmp/bench-v170}/bridge.log"; mkdir -p "$(dirname "$LOG")"; : > "$LOG"
M=$1; P=$2; BD=$3; shift 3
X=()
while [ $# -gt 0 ] && [ "$1" != "--" ]; do X+=("$1"); shift; done
shift
"$TOOLS/.build/debug/RigctldEmulator" -r "$M" -s "$P" -b "$BD" --trace -p 4533 "${X[@]}" > "$LOG" 2>&1 &
PID=$!
for i in $(seq 1 40); do nc -z localhost 4533 2>/dev/null && break; sleep 0.5; done
sleep 0.5
echo "--- connect trace"; grep -E " (TX|RX) " "$LOG" | cut -c1-110
N=$(wc -l < "$LOG")
for c in "$@"; do
  echo ">>> $c"
  printf "%s\n" "$c" | nc -w 2 localhost 4533
  sleep 0.3
  tail -n +$((N+1)) "$LOG" | grep -E " (TX|RX) " | cut -c1-110
  N=$(wc -l < "$LOG")
done
kill -INT $PID; wait $PID 2>/dev/null
tail -n +$((N+1)) "$LOG" | grep -E " (TX|RX) " | cut -c1-110 | sed "s/^/[close] /"
