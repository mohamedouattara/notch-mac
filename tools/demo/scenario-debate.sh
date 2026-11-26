#!/bin/bash
# Scénario : question posée en mode Débat (fichier passé dans QUESTION_FILE), jusqu'à la carte de résultat.
SOCK="$HOME/Library/Application Support/Notch/bus.sock"
sleep 1
curl -s -m 5 --unix-socket "$SOCK" -X POST --data-binary @"$QUESTION_FILE" "http://notch/chat?depth=debate" >/dev/null
for i in $(seq 1 240); do
  st=$(curl -s --unix-socket "$SOCK" http://notch/chat | /usr/bin/python3 -I -c "import json,sys;print(json.load(sys.stdin)['state'])")
  [ "$st" = idle ] && break; sleep 0.25
done
sleep 4
