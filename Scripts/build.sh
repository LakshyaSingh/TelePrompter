#!/bin/zsh
# Builds TelePrompter (Release), signs it, and installs it to /Applications/TelePrompter.app.
# A copy is kept in ./dist.noindex (".noindex" keeps it out of Spotlight so only one app shows up).
set -euo pipefail
cd "$(dirname "$0")/.."
command -v xcodegen >/dev/null && xcodegen generate >/dev/null
xcodebuild -project TelePrompter.xcodeproj -scheme TelePrompter -configuration Release \
  -derivedDataPath build.noindex/DerivedData build | grep -E "error:|BUILD" || true
rm -rf dist.noindex && mkdir -p dist.noindex
cp -R build.noindex/DerivedData/Build/Products/Release/TelePrompter.app dist.noindex/
# Sign with a stable identity so macOS remembers Microphone / Speech Recognition permission across builds
# (an ad-hoc signature changes every build, which makes macOS ask again).
IDENTITY=$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development|Developer ID Application/{print $2; exit}')
if [[ -n "$IDENTITY" ]]; then
  codesign --force --deep --sign "$IDENTITY" dist.noindex/TelePrompter.app && echo "Signed with: $IDENTITY"
else
  echo "No signing identity found; using ad-hoc signature (permissions may be asked again after each build)."
fi
# Install (quit the running copy first so the update takes effect)
pkill -f "TelePrompter.app/Contents/MacOS/TelePrompter" 2>/dev/null || true
sleep 0.5
rm -rf /Applications/TelePrompter.app
ditto dist.noindex/TelePrompter.app /Applications/TelePrompter.app
echo "Installed /Applications/TelePrompter.app"
