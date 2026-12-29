#!/bin/zsh
# Usage: Scripts/make_dmg.sh notes.md
# Builds a universal TelePrompter and packages it for a GitHub release. Upload both files to the release tagged v<version>:
#   dist.noindex/TelePrompter.dmg   what people download, and what the app downloads to update itself
#   dist.noindex/appcast.xml        tells installed copies about this version; notes.md is shown in the update window
# Raise MARKETING_VERSION and CURRENT_PROJECT_VERSION in project.yml first.
# Signed with the self-made certificate "TelePrompter Signing", always the same one: macOS then sees every version as the
# same app and keeps its microphone and speech permissions. (An Apple Development certificate would embed its owner's email.)
# It lives in ~/Library/Keychains/teleprompter-signing.keychain-db; that keychain's password is in the login keychain.
set -euo pipefail
cd "$(dirname "$0")/.."
NOTES="${1:?Pass a Markdown file with the release notes}"; [[ -s "$NOTES" ]]; NOTES="${NOTES:A}"
OUT="$PWD/dist.noindex"; WORK=$(mktemp -d); VOL="TelePrompter"
trap 'hdiutil detach "/Volumes/$VOL" -quiet 2>/dev/null || true; rm -rf "$WORK"' EXIT
[[ -e "/Volumes/$VOL" ]] && { echo "Eject /Volumes/$VOL first."; exit 1; }

xcodegen generate >/dev/null
xcodebuild -project TelePrompter.xcodeproj -scheme TelePrompter -configuration Release \
  -derivedDataPath build.noindex/Dist ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO build | grep -E "error:|BUILD"

mkdir -p "$OUT" "$WORK/root/.background"
ditto build.noindex/Dist/Build/Products/Release/TelePrompter.app "$WORK/root/TelePrompter.app"
strip -S -x "$WORK/root/TelePrompter.app/Contents/MacOS/TelePrompter"   # debug info contains local folder names
# Sign from the inside out. The XPC services are only for sandboxed apps, which this isn't.
CERT=D72BEE1A8A3DD51B2F69C3AF8118594282DECAB6
KEYCHAIN="$HOME/Library/Keychains/teleprompter-signing.keychain-db"
security unlock-keychain -p "$(security find-generic-password -a teleprompter-signing -w login.keychain-db)" "$KEYCHAIN"
sign() { codesign --force --sign $CERT --keychain "$KEYCHAIN" --timestamp=none "$@"; }
SPARKLE="$WORK/root/TelePrompter.app/Contents/Frameworks/Sparkle.framework"
rm -rf "$SPARKLE/XPCServices" "$SPARKLE/Versions/B/XPCServices"
sign "$SPARKLE/Versions/B/Autoupdate" "$SPARKLE/Versions/B/Updater.app" "$SPARKLE"
sign "$WORK/root/TelePrompter.app"     # also drops the debugging entitlement
codesign --verify --deep --strict "$WORK/root/TelePrompter.app"
# What macOS checks before it applies the permissions people gave an earlier version
codesign --verify -R="identifier \"com.local.TelePrompter\" and certificate leaf = H\"$CERT\"" "$WORK/root/TelePrompter.app"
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
    set bounds of w to {200, 140, 900, 622}     -- 700 × 450 plus the title bar
    set o to icon view options of w
    set arrangement of o to not arranged
    set icon size of o to 128
    set text size of o to 13
    set background picture of o to file ".background:background.png"
    set position of item "TelePrompter.app" to {283, 206}     -- dmg_background.swift leaves room for these two
    set position of item "Applications" to {553, 206}
    update without registering applications
    delay 1
    close
  end tell
end tell
OSA
# The disk gets the app's icon. Last, because hdiutil create leaves this file out and Finder's layout step removes it.
cp "/Volumes/$VOL/TelePrompter.app/Contents/Resources/AppIcon.icns" "/Volumes/$VOL/.VolumeIcon.icns"
SetFile -a C "/Volumes/$VOL"
sync; hdiutil detach "/Volumes/$VOL" -quiet
rm -f "$OUT/TelePrompter.dmg"
hdiutil convert "$WORK/rw.dmg" -quiet -format UDZO -imagekey zlib-level=9 -o "$OUT/TelePrompter.dmg"
hdiutil verify "$OUT/TelePrompter.dmg" -quiet && ls -lh "$OUT/TelePrompter.dmg" | awk '{print $5}'

# The update feed
plist() { /usr/libexec/PlistBuddy -c "Print $1" "$WORK/root/TelePrompter.app/Contents/Info.plist"; }
VERSION=$(plist CFBundleShortVersionString)
SIGNATURE=$(build.noindex/Dist/SourcePackages/artifacts/sparkle/Sparkle/bin/sign_update --account teleprompter "$OUT/TelePrompter.dmg")
[[ "$SIGNATURE" == *edSignature=* ]] || { echo "Couldn't sign the update."; exit 1; }
cat > "$OUT/appcast.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>TelePrompter</title>
    <item>
      <title>$VERSION</title>
      <pubDate>$(LC_ALL=C date "+%a, %d %b %Y %H:%M:%S %z")</pubDate>
      <sparkle:version>$(plist CFBundleVersion)</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$(plist LSMinimumSystemVersion)</sparkle:minimumSystemVersion>
      <description sparkle:format="markdown"><![CDATA[
$(cat "$NOTES")
]]></description>
      <enclosure url="https://github.com/LakshyaSingh/TelePrompter/releases/download/v$VERSION/TelePrompter.dmg" type="application/octet-stream" $SIGNATURE/>
    </item>
  </channel>
</rss>
XML
xmllint --noout "$OUT/appcast.xml" && echo "Wrote appcast.xml for $VERSION"
