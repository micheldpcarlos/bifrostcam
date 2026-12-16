#!/bin/bash
# Builds the signed phone app. With --publish, also releases it on GitHub as the current version.
# GitHub runs this when main gets a new version. On a Mac, it takes the release key from ~/.android
# and its password from the Keychain.
set -euo pipefail
cd "$(dirname "$0")"

version=$(sed -n 's/.*versionName = "\(.*\)".*/\1/p' app/build.gradle.kts)
if [[ -z ${BIFROSTCAM_KEYSTORE:-} ]]; then
  export BIFROSTCAM_KEYSTORE=$HOME/.android/bifrostcam-release.jks
  BIFROSTCAM_KEYSTORE_PASSWORD=$(security find-generic-password -s bifrostcam-release-key -w)
  export BIFROSTCAM_KEYSTORE_PASSWORD
fi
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
