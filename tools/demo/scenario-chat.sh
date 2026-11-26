#!/bin/bash
# Demo scenario: a chat in English with a Markdown answer (table, code), then a follow-up in French.
N="$HOME/Library/Application Support/Notch/bin/notch"; SOCK="$HOME/Library/Application Support/Notch/bus.sock"
waitidle() { for i in $(seq 1 200); do
  st=$(curl -s --unix-socket "$SOCK" http://notch/chat | /usr/bin/python3 -I -c "import json,sys;print(json.load(sys.stdin)['state'])")
  [ "$st" = idle ] && break; sleep 0.25; done; }
sleep 1
"$N" ask "LEFT JOIN vs INNER JOIN: a 3-row comparison table, then a 3-line SQL example." >/dev/null
waitidle; sleep 3
"$N" ask "Même chose en une phrase, en français." >/dev/null
waitidle; sleep 3
