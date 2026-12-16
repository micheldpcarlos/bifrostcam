#!/bin/bash
# Builds mac/build/BifrostCam.app, signed for this Mac only.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
app=build/BifrostCam.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/release/{BifrostCam,bifrostcam-decoder} "$app/Contents/MacOS/"
cp Info.plist "$app/Contents/"
cp ../bifrostcam ../vcam.py "$app/Contents/Resources/"
codesign --force --sign - "$app"
echo "Built mac/$app"
