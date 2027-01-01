#!/bin/bash
# Take the App Store screenshots of the app's own screens, in every store language,
# with the real forecasts of one past day. See docs/screenshot-plan.md.
#
# Usage: scripts/screenshots.sh --device <simulator name or UDID> --kind <iphone|ipad>
#          [--locales "en-US no sv"] [--date 2026-03-19T16:00:00Z] [--country iceland]
#
# Install a Debug build on the simulator first. The images go to a new folder in
# build/screenshots, for review. Nothing in fastlane/ changes. Turn an iPad to landscape first.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP=no.follesoe.iVarsom
GROUP=group.no.follesoe.iVarsom
DEVICE=""
KIND=""
LOCALES="en-US no sv"
DATE=""
COUNTRY=""

fail() { echo "Error: $*" >&2; exit 1; }
while [[ $# -gt 0 ]]; do
  [[ $# -ge 2 ]] || fail "Missing value for $1"
  case "$1" in
    --device) DEVICE="$2" ;;
    --kind) KIND="$2" ;;
    --locales) LOCALES="$2" ;;
    --date) DATE="$2" ;;
    --country) COUNTRY="$2" ;;
    *) fail "Unknown option $1" ;;
  esac
  shift 2
done
[[ -n "$DEVICE" ]] || fail "Specify a simulator with --device."
[[ "$KIND" == iphone || "$KIND" == ipad ]] || fail "Specify --kind iphone or ipad."
[[ -z "$COUNTRY" || "$COUNTRY" == iceland ]] || fail "Only Iceland has scenes of its own."
# Iceland only publishes current bulletins, so it needs a day that was recorded then.
COUNTRIES="(norway, sweden)"
if [[ "$COUNTRY" == iceland ]]; then COUNTRIES="(iceland)"; DATE="${DATE:-2026-12-29T18:30:00Z}"; fi
DATE="${DATE:-2026-03-19T16:00:00Z}"
[[ "$DATE" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{8}Z$ ]] || fail "Write the date like 2026-03-19T16:00:00Z."

DAY="${DATE%%T*}"
RECORDING="$ROOT_DIR/build/forecast-recordings/$DAY"
# The Swedish overview is the one answer the app can't fetch for a past day itself.
[[ -e "$RECORDING/www_lavinprognoser_se_en_json.json" ]] || "$ROOT_DIR/scripts/record_forecasts.py" "$DAY"

# Asking for the group by name fails, although simctl's help describes it.
CONTAINER="$(xcrun simctl get_app_container "$DEVICE" "$APP" groups | awk -F '\t' -v group="$GROUP" '$1 == group { print $2 }')"
[[ -d "$CONTAINER" ]] || fail "Install a Debug build of the app on $DEVICE first."
IN_APP="$CONTAINER/ForecastRecording"
OUTPUT="$ROOT_DIR/build/screenshots/$DAY-$KIND${COUNTRY:+-$COUNTRY}-$(date +%H%M%S)"
APPEARANCE="$(xcrun simctl ui "$DEVICE" appearance)"
PREFERENCES="$CONTAINER/Library/Preferences/$GROUP"
SAVED_PREFERENCES="$(mktemp)"

preferences() { xcrun simctl spawn "$DEVICE" defaults "$@"; }
preferences export "$PREFERENCES" "$SAVED_PREFERENCES"

finish() {
  # Keep what the app downloaded, so that the next run is quick and gives the same pictures.
  [[ -d "$IN_APP" ]] && cp -n "$IN_APP"/*.json "$RECORDING/" 2>/dev/null || true
  rm -rf "$IN_APP"
  xcrun simctl terminate "$DEVICE" "$APP" 2>/dev/null || true
  preferences delete "$PREFERENCES" favoriteRegionIds 2>/dev/null || true
  preferences import "$PREFERENCES" "$SAVED_PREFERENCES"
  rm -f "$SAVED_PREFERENCES"
  xcrun simctl ui "$DEVICE" appearance "$APPEARANCE"
  xcrun simctl status_bar "$DEVICE" clear
}
trap finish EXIT

mkdir -p "$IN_APP" "$OUTPUT"
cp "$RECORDING"/*.json "$IN_APP/"
xcrun simctl privacy "$DEVICE" grant location "$APP"

# The icons first and the time last, or the iPad shows the wrong weekday.
xcrun simctl status_bar "$DEVICE" override --wifiBars 3 --cellularBars 4 --batteryState charged --batteryLevel 100
xcrun simctl status_bar "$DEVICE" override --time "${DAY}T09:41:00.000+01:00"

# simctl can't turn a simulator, and a restart turns it back to portrait.
wait_for_landscape() {
  local image; image="$(mktemp)"
  for attempt in {1..60}; do
    xcrun simctl io "$DEVICE" screenshot "$image" >/dev/null 2>&1 || true
    [[ "$(magick identify -format '%[fx:w>h]' "$image" 2>/dev/null)" != 1 ]] || { rm -f "$image"; return; }
    [[ $attempt != 1 ]] || echo "Turn the simulator to landscape (Device > Rotate Left)."
    sleep 2
  done
  fail "The simulator is not in landscape."
}

# problem <image>: why the image can't be used, if so.
problem() {
  [[ "$(magick "$1" -gravity center -crop 80%x60%+0+0 +repage -resize 100x -format '%k' info:)" -gt 5 ]] \
    || { echo "the app has not drawn anything yet"; return; }
  # Real screenshots don't show the Dynamic Island, but the simulator draws it at times.
  [[ "$KIND" == ipad || "$(magick "$1" -gravity north -crop 1x1+0+95 -format '%[fx:maxima==0]' info:)" == 0 ]] \
    || echo "the Dynamic Island shows"
}

# launch <SKREDVARSEL_SCENE> <seconds to wait>
launch() {
  SIMCTL_CHILD_SKREDVARSEL_PREVIEW_DATE="$DATE" SIMCTL_CHILD_SKREDVARSEL_SCENE="$1" \
    xcrun simctl launch --terminate-running-process "$DEVICE" "$APP" \
    -AppleLanguages "($LANGUAGE)" -AppleLocale "$REGION" \
    -selectedForecastCountries "$COUNTRIES" >/dev/null
  sleep "$2"
}

# scene <file name> <SKREDVARSEL_SCENE> <seconds to wait> [dark]
scene() {
  xcrun simctl ui "$DEVICE" appearance "${4:-light}"
  launch "$2" "$3"
  local image="$OUTPUT/$LOCALE/$1.png" reason=""
  for _ in 1 2 3 4 5 6 7 8; do
    rm -f "$image"
    "$ROOT_DIR/scripts/screenshots_simulator.sh" \
      --device "$DEVICE" --locale "$LOCALE" --name "$1" --output-dir "$OUTPUT" >/dev/null 2>&1
    reason="$(problem "$image")"
    [[ -n "$reason" ]] || { echo "$LOCALE/$1"; return; }
    sleep 2
  done
  fail "$LOCALE/$1: $reason."
}

[[ "$KIND" == iphone ]] || wait_for_landscape
for LOCALE in $LOCALES; do
  # Swedish forecasts in the Swedish set, so that no Norwegian text appears there.
  case "$LOCALE" in
    en-US) LANGUAGE=en-US; REGION=en_US; MAIN=3017; FAVORITES="-int 3017 -int 3014"; POSITION=69.65,18.96 ;;
    no) LANGUAGE=nb; REGION=nb_NO; MAIN=3017; FAVORITES="-int 3017 -int 3014"; POSITION=69.65,18.96 ;;
    sv) LANGUAGE=sv; REGION=sv_SE; MAIN=100008; FAVORITES="-int 100008 -int 100003"; POSITION=68.35,18.83 ;;
    *) fail "No scenes for $LOCALE" ;;
  esac
  if [[ "$COUNTRY" == iceland ]]; then MAIN=200002; FAVORITES="-int 200002 -int 200001"; POSITION=65.68,-18.10; fi
  xcrun simctl location "$DEVICE" set "$POSITION"
  # Launch arguments can't carry a list of numbers.
  xcrun simctl terminate "$DEVICE" "$APP" 2>/dev/null || true
  preferences write "$PREFERENCES" favoriteRegionIds -array $FAVORITES
  # The first map on a simulator has no background yet.
  launch "map:$MAIN" 10
  if [[ "$COUNTRY" == iceland ]]; then
    launch "overview:$MAIN" 7
    scene 06_iceland_map "overview:$MAIN" 7
    scene 07_iceland_forecast "forecast:$MAIN" 9
    continue
  fi
  scene 02_map "map:$MAIN" 7
  if [[ "$LOCALE" == en-US && "$KIND" == ipad ]]; then
    # Two columns show the assessment, which Norway only writes in Norwegian. The English
    # iPad set shows the Icelandic forecast instead, and the map in dark.
    scene 08_map_dark "map:$MAIN" 7 dark
    continue
  fi
  # Long enough for the location arrow in the status bar to be gone.
  scene 03_forecast "forecast:$MAIN" 9
  [[ "$KIND" == ipad ]] || scene 04_regions list 6
  scene 08_forecast_dark "forecast:$MAIN" 6 dark
  # Södra Jämtlandsfjällen was split that day, and the map shows a level for each part.
  [[ "$LOCALE" != sv || "$KIND" == iphone ]] || scene 09_split_region map:100003 7
done

magick montage "$OUTPUT"/*/*.png -resize 420x -tile "x$(wc -w <<<"$LOCALES" | tr -d ' ')" -geometry +12+12 -background '#888' "$OUTPUT/contact-sheet.png"
echo "Contact sheet: $OUTPUT/contact-sheet.png"
