#!/bin/bash
# Demo scenario: a chat in English with a Markdown answer (table, code), then a follow-up in French.
set -euo pipefail
SOCK="$HOME/Library/Application Support/Notch/bus.sock"
request() { curl -fsS --unix-socket "$SOCK" "$@"; }
waitidle() {
  for _ in $(seq 1 80); do
    state=$(request http://notch/chat | /usr/bin/python3 -I -c 'import json,sys; d=json.load(sys.stdin); print("failed" if "error" in d else d["state"])')
    case "$state" in
      idle) return 0 ;;
      failed) return 1 ;;
    esac
    sleep 0.5
  done
  return 1
}
sleep 1
request --data-binary "LEFT JOIN vs INNER JOIN: a 3-row comparison table, then a 3-line SQL example." \
  'http://notch/chat?agent=codex&depth=quick&effort=low' >/dev/null
waitidle; sleep 3
request --data-binary "Même chose en une phrase, en français." 'http://notch/chat?depth=quick' >/dev/null
waitidle; sleep 3
