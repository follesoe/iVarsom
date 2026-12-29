#!/bin/bash
# Take a macOS App Store screenshot of the Skredvarsel app.
#
# This script:
#   1. Resizes the app window to 1280x826 points, including its title bar
#   2. Captures a screenshot of the window
#   3. Saves it with the next available number in the correct locale folder
#
# The locale is auto-detected from macOS system language, or pass --locale.
# Optionally pass a descriptive name suffix after --.
#
# Usage:
#   ./scripts/screenshots_mac.sh                          # auto name + locale
#   ./scripts/screenshots_mac.sh -- region_details        # custom name suffix
#   ./scripts/screenshots_mac.sh --locale no              # override locale
#   ./scripts/screenshots_mac.sh --locale sv -- map_dark  # both
#
# Output example: fastlane/screenshots_osx/no/1_region_details.png

set -euo pipefail

BUNDLE_ID="no.follesoe.iVarsom"

# Capture 800 points of app content below the 26-point system title bar.
# This also excludes macOS window controls and the screen-sharing indicator.
# Both 1280x800 and the Retina 2560x1600 output are accepted Mac App Store sizes.
WINDOW_WIDTH=1280
WINDOW_HEIGHT=826
command -v magick >/dev/null || { echo "ImageMagick is required." >&2; exit 1; }

# Parse arguments
LOCALE_OVERRIDE=""
NAME_SUFFIX=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --locale)
      [[ $# -ge 2 ]] || { echo "Missing locale." >&2; exit 1; }
      LOCALE_OVERRIDE="$2"
      shift 2
      ;;
    --)
      shift
      NAME_SUFFIX="$*"
      break
      ;;
    *)
      echo "Usage: $0 [--locale <en-US|no|sv>] [-- <name_suffix>]"
      exit 1
      ;;
  esac
done

# Map macOS system language to fastlane locale directory name
detect_fastlane_locale() {
  local sys_lang
  sys_lang=$(defaults read NSGlobalDomain AppleLocale 2>/dev/null || echo "en_US")

  case "$sys_lang" in
    nb*|nn*)  echo "no" ;;
    sv*)      echo "sv" ;;
    *)        echo "en-US" ;;
  esac
}

if [[ -n "$LOCALE_OVERRIDE" ]]; then
  FASTLANE_LOCALE="$LOCALE_OVERRIDE"
else
  FASTLANE_LOCALE=$(detect_fastlane_locale)
fi

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
[[ "$FASTLANE_LOCALE" =~ ^[a-z]{2}(-[A-Z]{2})?$ && -d "$SCRIPT_DIR/../fastlane/metadata_osx/$FASTLANE_LOCALE" ]] || { echo "Unsupported store locale." >&2; exit 1; }
NAME_SUFFIX="${NAME_SUFFIX// /_}"
[[ -z "$NAME_SUFFIX" || "$NAME_SUFFIX" =~ ^[a-zA-Z0-9_-]+$ ]] || { echo "Invalid screenshot name." >&2; exit 1; }
SCREENSHOT_DIR="$SCRIPT_DIR/../fastlane/screenshots_osx/$FASTLANE_LOCALE"

# Ensure output directory exists
mkdir -p "$SCREENSHOT_DIR"

# Get the PID from the bundle ID (locale-independent)
APP_PID=$(osascript -e "tell application \"System Events\" to get unix id of first process whose bundle identifier is \"$BUNDLE_ID\"" 2>/dev/null || true)
if [[ -z "$APP_PID" ]]; then
  echo "Error: No running app found with bundle ID $BUNDLE_ID. Please launch the app first."
  exit 1
fi

# Target the app scene, not a transient overlay or attached sheet.
osascript - "$APP_PID" "$WINDOW_WIDTH" "$WINDOW_HEIGHT" <<'APPLESCRIPT'
on run argv
  tell application "System Events"
    tell (first process whose unix id is (item 1 of argv as integer))
      set frontmost to true
      repeat with candidate in windows
        if (value of attribute "AXIdentifier" of candidate) is "SceneWindow" then
          set position of candidate to {0, 25}
          set size of candidate to {item 2 of argv as integer, item 3 of argv as integer}
          return
        end if
      end repeat
      error "No app scene window found."
    end tell
  end tell
end run
APPLESCRIPT

# Brief pause to let the window settle after resize
sleep 0.5

# Append after existing captures, accepting both old and zero-padded names.
NEXT_NUM=1
for existing in "$SCREENSHOT_DIR"/*.png; do
  prefix="$(basename "$existing")"
  prefix="${prefix%%_*}"
  if [[ "$prefix" =~ ^[0-9]+$ ]] && (( 10#$prefix >= NEXT_NUM )); then
    NEXT_NUM=$(( 10#$prefix + 1 ))
  fi
done
printf -v NEXT_NUM '%02d' "$NEXT_NUM"

# Build filename
if [[ -n "$NAME_SUFFIX" ]]; then
  # Replace spaces with underscores
  NAME_SUFFIX="${NAME_SUFFIX// /_}"
  FILENAME="${NEXT_NUM}_${NAME_SUFFIX}.png"
else
  FILENAME="${NEXT_NUM}_screenshot.png"
fi

OUTPUT_PATH="$SCREENSHOT_DIR/$FILENAME"

# Get the CGWindow ID for screencapture using PID (locale-independent)
WINDOW_ID=$(swift -e "
import CoreGraphics
let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as! [[String: Any]]
for w in windows {
    if let pid = w[kCGWindowOwnerPID as String] as? Int,
       pid == $APP_PID,
       let layer = w[kCGWindowLayer as String] as? Int,
       layer == 0,
       let bounds = w[kCGWindowBounds as String] as? [String: Any],
       let width = bounds[\"Width\"] as? Double, width >= 500,
       let height = bounds[\"Height\"] as? Double, height >= 400,
       let num = w[kCGWindowNumber as String] as? Int {
        print(num)
        break
    }
}
")

# Capture the window (no shadow), then remove alpha without resizing the UI.
TEMP_DIR=$(mktemp -d)
trap 'rm -rf "$TEMP_DIR"' EXIT
screencapture -a -o -l "$WINDOW_ID" "$TEMP_DIR/raw.png"
SIZE=$(magick identify -format '%wx%h' "$TEMP_DIR/raw.png")
case "$SIZE" in
  1280x826) CROP="1280x800+0+26" ;;
  2560x1652) CROP="2560x1600+0+52" ;;
  *) echo "Unexpected capture size: $SIZE. Check the window and display." >&2; exit 1 ;;
esac
magick "$TEMP_DIR/raw.png" -crop "$CROP" +repage -background white -alpha remove -alpha off "PNG24:$OUTPUT_PATH"

echo "Saved: $OUTPUT_PATH"
echo "  Locale: $FASTLANE_LOCALE"
echo "  File:   $FILENAME"
