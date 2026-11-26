#!/bin/bash
# Scénario : question posée en mode Débat (fichier passé dans QUESTION_FILE), jusqu'à la carte de résultat.
set -euo pipefail
SOCK="$HOME/Library/Application Support/Notch/bus.sock"
sleep 1
curl -fsS -m 5 --unix-socket "$SOCK" --data-binary @"$QUESTION_FILE" 'http://notch/chat?depth=debate&web=1' >/dev/null
for _ in $(seq 1 120); do
  state=$(curl -fsS --unix-socket "$SOCK" http://notch/chat | /usr/bin/python3 -I -c 'import json,sys; d=json.load(sys.stdin); print("failed" if "error" in d or "multiAgentUnavailable" in d else d["state"])')
  case "$state" in
    idle) sleep 4; exit 0 ;;
    failed) exit 1 ;;
  esac
  sleep 0.5
done
exit 1
