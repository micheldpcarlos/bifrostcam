#!/bin/bash
# Checks what BifrostCam needs, then builds the menu bar app into /Applications.
set -euo pipefail
cd "$(dirname "$0")"

APP=/Applications/BifrostCam.app
ID=io.github.micheldpcarlos.bifrostcam

die() { echo "install: $*" >&2; exit 1; }
found() { echo "  ✓ $1"; }
missing() { echo "  ✗ $1"; }

echo "Checking requirements"
macos=$(sw_vers -productVersion)
((${macos%%.*} >= 14)) || die "macOS 14 or newer is needed, this Mac has $macos"
found "macOS $macos"

# /usr/bin/swift and python3 exist without the tools, so ask for the tools themselves.
if ! xcode-select -p >/dev/null 2>&1; then
  missing "Apple's command line tools"
  die "run: xcode-select --install, then start this again"
fi
swift --version >/dev/null 2>&1 || die "Swift doesn't run, open Xcode once or run: sudo xcodebuild -license"
python3 --version >/dev/null 2>&1 || die "python3 doesn't run, run: xcode-select --install"
found "Apple's command line tools"

casks=()
if command -v adb >/dev/null; then found adb; else missing adb; casks+=(android-platform-tools); fi
if open -Ra OBS 2>/dev/null; then found OBS; else missing OBS; casks+=(obs); fi

if ((${#casks[@]})); then
  command -v brew >/dev/null || die "install Homebrew from https://brew.sh, then start this again"
  read -r -p "Install ${casks[*]} with Homebrew? [y/N] " answer || true
  [[ ${answer:-} == [yY]* ]] || die "stopped, nothing was installed"
  brew install --cask "${casks[@]}"
fi

echo "Building"
./build.sh

echo "Removing the old version"
if pgrep -xq BifrostCam; then
  osascript -e "tell application id \"$ID.mac\" to quit" >/dev/null
  for _ in {1..30}; do pgrep -xq BifrostCam || break; sleep 0.5; done
  ! pgrep -xq BifrostCam || die "BifrostCam is still open, quit it from its menu and start this again"
fi
# Copies started from a terminal, also from another folder, and anything they left behind.
running='^/bin/bash ([^ ]*/)?bifrostcam( |$)|/bifrostcam-decoder [0-9]|/vcam\.py start'
if pgrep -fq "$running"; then
  pkill -TERM -f "$running" || true
  for _ in {1..20}; do pgrep -fq "$running" || break; sleep 0.5; done
  ! pgrep -fq "$running" || die "another bifrostcam is still running, stop it with Ctrl-C and start this again"
fi
rm -rf "$APP"
cp -R build/BifrostCam.app "$APP"
open "$APP"
echo "Installed. BifrostCam is the camera icon in the menu bar."

if [[ $(adb get-state 2>/dev/null) == device ]] && ! adb shell pm path "$ID" >/dev/null 2>&1; then
  read -r -p "The connected phone doesn't have the app yet. Install it? [y/N] " answer || true
  [[ ${answer:-} != [yY]* ]] || ../bifrostcam install
fi
