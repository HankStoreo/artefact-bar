#!/bin/sh
# make media: render the demo's frames offscreen from invented data (never a screen recording),
# then encode docs/media/demo.mp4 (for articles) and docs/media/demo.gif (for the README).
# Needs ffmpeg and gifski (both on Homebrew: brew install ffmpeg gifski). Not part of `make check`.
set -eu
cd "$(dirname "$0")/.."

for tool in ffmpeg gifski; do
  command -v "$tool" >/dev/null 2>&1 || { echo "media: $tool not found (brew install $tool)" >&2; exit 1; }
done

FRAMES=build/media-frames
GIF_FRAMES=build/media-gif
GIF_WIDTH=560   # pixels, about 1.25x the panel's point width
GIF_FPS=12

swift run --quiet ArtefactBar --media "$FRAMES"
mkdir -p docs/media
rm -rf "$GIF_FRAMES" && mkdir -p "$GIF_FRAMES"

# Constant frame rate from the concat list; even dimensions for H.264.
ffmpeg -loglevel error -y -f concat -i "$FRAMES/frames.txt" \
  -vf "fps=30,scale=trunc(iw/2)*2:trunc(ih/2)*2,format=yuv420p" \
  -c:v libx264 -crf 20 -movflags +faststart docs/media/demo.mp4

ffmpeg -loglevel error -y -f concat -i "$FRAMES/frames.txt" \
  -vf "fps=$GIF_FPS,scale=$GIF_WIDTH:-1:flags=lanczos" "$GIF_FRAMES/f%04d.png"
gifski --quiet --fps "$GIF_FPS" --width "$GIF_WIDTH" --quality 80 -o docs/media/demo.gif "$GIF_FRAMES"/f*.png

ls -l docs/media/demo.gif docs/media/demo.mp4 | awk '{print "media: " $9 " " $5 " bytes"}'
