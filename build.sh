#!/bin/zsh
# Builds SpeedBar.app into ./build.
# Usage: ./build.sh [--universal] [--run] [--install]
#   --universal  build for Apple silicon and Intel (used for releases)
set -euo pipefail
cd "$(dirname "$0")"

APP="build/SpeedBar.app"
ARCH_FLAGS=()
[[ " $* " == *" --universal "* ]] && ARCH_FLAGS=(--arch arm64 --arch x86_64)
swift build -c release "${ARCH_FLAGS[@]}"
BIN="$(swift build -c release "${ARCH_FLAGS[@]}" --show-bin-path)/SpeedBar"

[[ -f Support/AppIcon.icns ]] || swift scripts/make-icon.swift Support/AppIcon.icns

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/SpeedBar"
cp Support/Info.plist "$APP/Contents/Info.plist"
cp Support/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - --timestamp=none "$APP" >/dev/null
echo "Built $APP"

if [[ " $* " == *" --install "* ]]; then
  pkill -x SpeedBar 2>/dev/null || true
  rm -rf /Applications/SpeedBar.app
  cp -R "$APP" /Applications/
  APP="/Applications/SpeedBar.app"
  echo "Installed to $APP"
fi

if [[ " $* " == *" --run "* || " $* " == *" --install "* ]]; then
  pkill -x SpeedBar 2>/dev/null || true
  open "$APP"
fi
