#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ "$(uname -s)" != Darwin ]]; then echo 'Build requires macOS and Xcode command line tools.'; exit 1; fi
swift build -c release
BIN=$(swift build -c release --show-bin-path)
APP="$PWD/dist/DockTune.app"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN/DockTune" "$APP/Contents/MacOS/DockTune"
cp Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
echo "Built $APP"
