#!/bin/bash
# Enregistre la zone de l'encoche pendant un scénario, puis produit un GIF optimisé.
# Usage : record.sh <sortie.gif> <durée s> <hauteur pt> <scénario (commande shell)> [accélération]
set -euo pipefail
OUT="$1"; DUR="$2"; H="$3"; SCENARIO="$4"; SPEED="${5:-1}"
DIR="$(cd "$(dirname "$0")" && pwd)"; TMP="$(mktemp -d)"
BG= REC=
cleanup() {
  if [ -n "$REC" ]; then kill "$REC" 2>/dev/null || true; fi
  if [ -n "$BG" ]; then kill "$BG" 2>/dev/null || true; fi
  rm -rf "$TMP"
}
trap cleanup EXIT
SW="${SCREEN_WIDTH:-1512}"   # largeur de l'écran en points
W=760; X=$(( (SW - W) / 2 ))
swift "$DIR/backdrop.swift" $(( DUR + 4 )) & BG=$!
sleep 2.5
screencapture -x -V "$DUR" -R "$X,0,$W,$H" "$TMP/clip.mov" & REC=$!
START=$(date +%s.%N)
sleep 0.4
bash -c "$SCENARIO"
KEEP=$(echo "$(date +%s.%N) - $START + 2" | bc)   # la vidéo s'arrête 2 s après la fin du scénario
wait "$REC"; REC=
kill "$BG" 2>/dev/null || true; BG=
# GIF : 24 images/s, 760 px de large, palette optimisée (rendu net, fichier léger)
ffmpeg -loglevel error -y -t "$KEEP" -i "$TMP/clip.mov" -vf "setpts=PTS/$SPEED,fps=${FPS:-24},scale=760:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=${COLORS:-192}:stats_mode=diff[p];[b][p]paletteuse=dither=sierra2_4a:diff_mode=rectangle" "$OUT"
ls -lh "$OUT" | awk '{print $5, $9}'
