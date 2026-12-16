#!/bin/bash
# Builds the signed phone app. With --publish, also releases it on GitHub as the current version.
# Needs the release key in ~/.android and its password in the macOS Keychain.
set -euo pipefail
cd "$(dirname "$0")"

version=$(sed -n 's/.*versionName = "\(.*\)".*/\1/p' app/build.gradle.kts)
export BIFROSTCAM_KEYSTORE=$HOME/.android/bifrostcam-release.jks
BIFROSTCAM_KEYSTORE_PASSWORD=$(security find-generic-password -s bifrostcam-release-key -w)
export BIFROSTCAM_KEYSTORE_PASSWORD
[[ -n ${ANDROID_HOME:-} || -e local.properties ]] || export ANDROID_HOME=$HOME/Library/Android/sdk

if [[ ${1:-} == --publish ]]; then
  git fetch --quiet origin main
  [[ -z $(git status --porcelain) && $(git rev-parse HEAD) == $(git rev-parse origin/main) ]] ||
    { echo "release: commit and push to main first" >&2; exit 1; }
fi

./gradlew --quiet --no-daemon testDebugUnitTest assembleRelease
apk=app/build/outputs/apk/release/bifrostcam.apk
cp app/build/outputs/apk/release/app-release.apk "$apk"
echo "Built $apk"

if [[ ${1:-} == --publish ]]; then
  gh release create "v$version" "$apk" --target "$(git rev-parse HEAD)" --title "BifrostCam $version" \
    --notes "The Android app for BifrostCam. Install it with \`./bifrostcam install\`; see the README for setup."
fi
