#!/bin/bash
# Build the promo video from the recordings and pictures in build/promo: 9:16 for Instagram and
# 4:5 for LinkedIn. The devices take most of the time, about a quarter of an hour for both.
# The length is in timing.py, the movement in render.py and the texts with their times in captions.json.
# After a change of the movement, look for jumps with: render.py story|post --check
#
# Usage: scripts/promo/build.sh [--locale no|sv|en-US] [--only story|post] [--text-only]
#   --text-only   keep the rendered devices, and only put text and backdrop on them again
#
# build/promo/clips     recordings: iphone-<locale>-{widgets,forecast,map}, ipad-<locale>-map, watch-<locale>-app
# build/promo/stills    <locale>/{sweden,norway}_{map,forecast}.png, the neighbor in the scene with three countries
# The other pictures come from the store set in fastlane. What differs between the languages is at the top of render.py.
#
# PYTHON must have Blender's module: uv venv --python 3.11 build/promo/env
#   uv pip install --python build/promo/env/bin/python bpy==4.5.4 numpy pillow
set -euo pipefail
cd "$(dirname "$0")/../.."

PYTHON="${PYTHON:-build/promo/env/bin/python}"
LOCALE=no
FORMATS="story post"
RENDER=1
while [[ $# -gt 0 ]]; do
  case "$1" in
    --locale) LOCALE="$2"; shift 2 ;;
    --only) FORMATS="$2"; shift 2 ;;
    --text-only) RENDER=""; shift ;;
    *) echo "Unknown option $1" >&2; exit 1 ;;
  esac
done
[[ -x "$PYTHON" ]] || { echo "Error: no Python at $PYTHON. See the top of this script." >&2; exit 1; }

if [[ -n "$RENDER" ]]; then
  for clip in build/promo/clips/*-"$LOCALE"-*.mp4; do
    folder="build/promo/frames/$(basename "$clip" .mp4)"
    [[ -d "$folder" ]] && continue
    mkdir -p "$folder"
    # Recordings of a simulator have uneven frame times. JPEG always means BT.601 and the recordings are BT.709:
    # without the conversion, the danger colors come out darker than in the app.
    ffmpeg -v error -i "$clip" -vf "fps=30:start_time=0,scale=out_color_matrix=bt601:out_range=pc" -q:v 2 "$folder/%04d.jpg"
  done
  FRAMES="$("$PYTHON" -c 'import sys; sys.path.insert(0, "scripts/promo"); import timing; print(timing.FRAMES)')"
  # Two Blenders per format, each with one half of the video.
  jobs=()
  for format in $FORMATS; do
    rm -rf "build/promo/render/$LOCALE-$format"
    for frames in "0-$((FRAMES / 2 - 1))" "$((FRAMES / 2))-$((FRAMES - 1))"; do
      "$PYTHON" scripts/promo/render.py "$format" --locale "$LOCALE" --frames "$frames" > "build/promo/$LOCALE-$format-$frames.log" 2>&1 &
      jobs+=($!)
    done
  done
  for job in "${jobs[@]}"; do
    wait "$job" || { echo "Error: rendering failed. See build/promo/*.log." >&2; exit 1; }
  done
fi
for format in $FORMATS; do "$PYTHON" scripts/promo/compose.py "$format" --locale "$LOCALE"; done
