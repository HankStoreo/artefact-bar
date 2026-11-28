#!/bin/sh
# make media: render the README's media offscreen from invented data (never a screen recording).
#   docs/media/   what the README shows, committed: demo.gif, mark.gif, suggestions.png
#   build/media/  for articles, not committed: demo.mp4, mark.mp4
# The gifs keep the frames' 2x pixels and the README shows them at their point size, so they stay
# sharp on a Retina screen. Needs ffmpeg and gifski (brew install ffmpeg gifski). Not part of `make check`.
set -eu
cd "$(dirname "$0")/.."

for tool in ffmpeg gifski; do
  command -v "$tool" >/dev/null 2>&1 || { echo "media: $tool not found (brew install $tool)" >&2; exit 1; }
done

FRAMES=build/media-frames
GIF_FRAMES=build/media-gif
GIF_QUALITY=95
DEMO_FPS=12
MARK_FPS=15

swift run --quiet ArtefactBar --media "$FRAMES"
mkdir -p docs/media build/media
cp "$FRAMES/suggestions.png" docs/media/suggestions.png

# encode <frames dir> <name> <gif fps> <pixel width>: name.mp4 to build/media, name.gif to docs/media.
encode() {
  dir=$1 name=$2 fps=$3 width=$4
  # Constant frame rate from the concat list; even dimensions for H.264.
  ffmpeg -loglevel error -y -f concat -i "$dir/frames.txt" \
    -vf "fps=30,scale=trunc(iw/2)*2:trunc(ih/2)*2,format=yuv420p" \
    -c:v libx264 -crf 20 -movflags +faststart "build/media/$name.mp4"
  rm -rf "$GIF_FRAMES" && mkdir -p "$GIF_FRAMES"
  ffmpeg -loglevel error -y -f concat -i "$dir/frames.txt" -vf "fps=$fps" "$GIF_FRAMES/f%04d.png"
  gifski --quiet --fps "$fps" --quality "$GIF_QUALITY" --width "$width" -o "docs/media/$name.gif" "$GIF_FRAMES"/f*.png
}

# gifski shrinks anything past about 800x600 unless given the width, so name it.
encode "$FRAMES" demo "$DEMO_FPS" 896
encode "$FRAMES/mark" mark "$MARK_FPS" 1040

ls -l docs/media/* build/media/* | awk '{print "media: " $9 " " $5 " bytes"}'
