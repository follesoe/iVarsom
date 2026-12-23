#!/bin/bash
# Capture the visible iPhone/iPad simulator into a fastlane locale folder.
# Compose the screen and set the app language before running this script.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
LOCALE=""
DEVICE=""
NAME=""
OUTPUT_DIR="$ROOT_DIR/fastlane/screenshots_ios"

usage() {
  echo "Usage: $0 --locale <en-US|no|sv> --device <name-or-UDID> --name <filename-without-extension> [--output-dir <directory>]"
}
fail() { echo "Error: $*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --locale|--device|--name|--output-dir)
      [[ $# -ge 2 && -n "$2" && "$2" != --* ]] || fail "Missing value for $1"
      case "$1" in
        --locale) LOCALE="$2" ;;
        --device) DEVICE="$2" ;;
        --name) NAME="$2" ;;
        --output-dir) OUTPUT_DIR="$2" ;;
      esac
      shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 1 ;;
  esac
done

[[ -n "$DEVICE" ]] || fail "Specify a simulator device."
[[ "$LOCALE" =~ ^[a-z]{2}(-[A-Z]{2})?$ ]] || fail "Specify an App Store locale."
if [[ "$OUTPUT_DIR" == "$ROOT_DIR/fastlane/screenshots_ios" ]]; then
  [[ -d "$ROOT_DIR/fastlane/metadata_ios/$LOCALE" ]] || fail "No metadata directory for $LOCALE; use --output-dir for non-store review images."
fi
[[ "$NAME" =~ ^[a-zA-Z0-9_-]+$ ]] || fail "Use letters, digits, underscores and hyphens in the filename."
command -v magick >/dev/null || fail "ImageMagick is required."
OUTPUT_PATH="$OUTPUT_DIR/$LOCALE/$NAME.png"
[[ ! -e "$OUTPUT_PATH" ]] || fail "File already exists: $OUTPUT_PATH"
TEMP_DIR=$(mktemp -d)
trap 'rm -rf "$TEMP_DIR"' EXIT
xcrun simctl io "$DEVICE" screenshot --type=png --display=primary --mask=ignored "$TEMP_DIR/raw.png"
magick "$TEMP_DIR/raw.png" -alpha off "PNG24:$TEMP_DIR/screenshot.png"
[[ $(magick "$TEMP_DIR/screenshot.png" -format '%[fx:maxima==0]' info:) == 0 ]] || fail "The simulator display is black."
mkdir -p "$OUTPUT_DIR/$LOCALE"
mv "$TEMP_DIR/screenshot.png" "$OUTPUT_PATH"
echo "Saved: $OUTPUT_PATH ($(magick identify -format '%wx%h' "$OUTPUT_PATH"), RGB without alpha)"
echo "Review the content, language and App Store size class before upload."
