#!/bin/bash
# Renders the film: ./film/build.sh [boulevard|pool|horizons] [output.mp4]
set -euo pipefail
cd "$(dirname "$0")"; TRACK="${1:-horizons}"; OUT="${2:-TelePrompter-$TRACK.mp4}"; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
node music.mjs "$TRACK" "$T/song.wav" "$T/song.json"
node render.mjs movie "$T/song.json" "$T/picture.mp4" "${WORKERS:-8}"
# one constant gain to -14 LUFS, limited to -1.5 dB, so the song's dynamics stay as they were mixed
I=$(ffmpeg -hide_banner -i "$T/song.wav" -af ebur128 -f null - 2>&1 | grep "I:" | tail -1 | awk '{print $2}')
G=$(echo "-14 - ($I)" | bc -l)
ffmpeg -v error -y -i "$T/picture.mp4" -i "$T/song.wav" -af "volume=${G}dB,aresample=192000,alimiter=limit=0.82:attack=2:release=60:level=0,aresample=48000" -c:v copy -c:a aac -b:a 256k -shortest -movflags +faststart "$OUT"
