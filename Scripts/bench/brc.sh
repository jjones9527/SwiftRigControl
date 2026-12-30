#!/bin/bash
# brc.sh: compact br.sh, one line per command; Icom echo frames and CI-V addresses dropped.
"$(dirname "$0")/br.sh" "$@" 2>&1 | grep -Ev " RX FE FE (88|7A|A2|86) E0" \
  | sed -E "s/^(\[close\] )?[0-9:.]+ /\1/; s/  \|.*//; s/FE FE (.. E0|E0 ..) //; s/ FD\$//" \
  | paste -sd"~" - | sed "s/~>>>/\n>>>/g; s/~/ | /g" | cut -c1-600
echo
