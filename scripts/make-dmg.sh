#!/bin/zsh
# Builds a universal SpeedBar.app and packages it as a drag-to-Applications DMG.
# Output: build/SpeedBar-<version>.dmg
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Support/Info.plist)
NAME="SpeedBar"
DMG="build/$NAME-$VERSION.dmg"
STAGE="build/dmg-stage"
RW="build/$NAME-rw.dmg"

./build.sh --universal

rm -rf "$STAGE" "$RW" "$DMG"
mkdir -p "$STAGE"
cp -R "build/$NAME.app" "$STAGE/"
ln -s /Applications "$STAGE/Applications"

# Writable image first so we can give the volume the app icon.
hdiutil create -quiet -volname "$NAME" -srcfolder "$STAGE" -fs HFS+ -format UDRW -ov "$RW"
MOUNT=$(hdiutil attach -nobrowse -noautoopen "$RW" | awk -F'\t' '/\/Volumes\//{print $NF}')
cp Support/AppIcon.icns "$MOUNT/.VolumeIcon.icns"
SetFile -a C "$MOUNT"
hdiutil detach -quiet "$MOUNT"

hdiutil convert -quiet "$RW" -format UDZO -imagekey zlib-level=9 -o "$DMG"
rm -rf "$STAGE" "$RW"

echo "Created $DMG ($(du -h "$DMG" | cut -f1))"
shasum -a 256 "$DMG"
