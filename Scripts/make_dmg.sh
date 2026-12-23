#!/bin/zsh
# Builds a universal TelePrompter and packages it as dist.noindex/TelePrompter.dmg for a GitHub release.
# Signed ad hoc on purpose: an Apple Development certificate would embed its owner's email in the download.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="$PWD/dist.noindex"; WORK=$(mktemp -d); VOL="TelePrompter"
trap 'hdiutil detach "/Volumes/$VOL" -quiet 2>/dev/null || true; rm -rf "$WORK"' EXIT
[[ -e "/Volumes/$VOL" ]] && { echo "Eject /Volumes/$VOL first."; exit 1; }

xcodegen generate >/dev/null
xcodebuild -project TelePrompter.xcodeproj -scheme TelePrompter -configuration Release \
  -derivedDataPath build.noindex/Dist ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO build | grep -E "error:|BUILD"

mkdir -p "$OUT" "$WORK/root/.background"
ditto build.noindex/Dist/Build/Products/Release/TelePrompter.app "$WORK/root/TelePrompter.app"
strip -S -x "$WORK/root/TelePrompter.app/Contents/MacOS/TelePrompter"   # debug info contains local folder names
codesign --force --deep --sign - "$WORK/root/TelePrompter.app"     # also drops the debugging entitlement
codesign --verify --deep --strict "$WORK/root/TelePrompter.app"
if grep -rqa "$HOME" "$WORK/root/TelePrompter.app"; then echo "Local paths found in the app, stopping."; exit 1; fi
ln -s /Applications "$WORK/root/Applications"
swift Scripts/dmg_background.swift "$WORK/root/.background/background.png"

hdiutil create -quiet -volname "$VOL" -srcfolder "$WORK/root" -fs HFS+ -format UDRW -size 40m "$WORK/rw.dmg"
hdiutil attach "$WORK/rw.dmg" -quiet -noautoopen
osascript <<OSA
tell application "Finder"
  tell disk "$VOL"
    open
    set w to container window
    set current view of w to icon view
    set toolbar visible of w to false
    set statusbar visible of w to false
    set bounds of w to {200, 140, 840, 568}
    set o to icon view options of w
    set arrangement of o to not arranged
    set icon size of o to 112
    set text size of o to 13
    set background picture of o to file ".background:background.png"
    set position of item "TelePrompter.app" to {170, 195}
    set position of item "Applications" to {470, 195}
    update without registering applications
    delay 1
    close
  end tell
end tell
OSA
sync; hdiutil detach "/Volumes/$VOL" -quiet
rm -f "$OUT/TelePrompter.dmg"
hdiutil convert "$WORK/rw.dmg" -quiet -format UDZO -imagekey zlib-level=9 -o "$OUT/TelePrompter.dmg"
hdiutil verify "$OUT/TelePrompter.dmg" -quiet && ls -lh "$OUT/TelePrompter.dmg" | awk '{print $5}'
