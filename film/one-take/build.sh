#!/bin/bash
# Renders the film: ./build.sh out.mp4 [height] [samples] [workers]     needs Google Chrome, node and ffmpeg
set -euo pipefail
cd "$(dirname "$0")"; OUT="$1"; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
node sound.mjs "$T/mix.wav"; node render.mjs movie "$T/picture.mp4" "${2:-2160}" "${3:-32}" "${4:-5}"
I=$(ffmpeg -hide_banner -i "$T/mix.wav" -af ebur128 -f null - 2>&1 | grep "I:" | tail -1 | awk '{print $2}'); G=$(echo "-14 - ($I)" | bc -l)
ffmpeg -v error -y -i "$T/picture.mp4" -i "$T/mix.wav" -af "volume=${G}dB,aresample=192000,alimiter=limit=0.82:attack=2:release=60:level=0,aresample=48000" -c:v copy -c:a aac -b:a 256k -shortest -movflags +faststart "$OUT"
