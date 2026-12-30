#!/bin/bash
# Replace the app previews in an open iOS draft with the movies in fastlane/app_previews_ios/<locale>/.
# Changes nothing else in the draft. This does not submit or release the app.

set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo "Usage: $0 <version> (for example: $0 6.1)" >&2
  exit 1
fi

cd "$(dirname "$0")/.."
exec fastlane ios upload_previews "version:$1"
