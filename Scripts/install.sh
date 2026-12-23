#!/bin/zsh
# Builds the Release app and installs it in ~/Applications. Nothing leaves this Mac.
# Signs with an Apple Development certificate when SIGN_IDENTITY names one, and ad-hoc otherwise.
set -euo pipefail
cd "${0:A:h}/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
mkdir -p build/logs "$HOME/Applications"
log=build/logs/release.log
xcodebuild build -project AskAll.xcodeproj -scheme AskAll -configuration Release -destination "platform=macOS,arch=$(uname -m)" \
  -derivedDataPath build/ReleaseData ONLY_ACTIVE_ARCH=YES CODE_SIGN_IDENTITY="${SIGN_IDENTITY:--}" > "$log" 2>&1 \
  || { /usr/bin/grep -E '(error|warning):' "$log" | sort -u; exit 1; }
# Xcode's App Intents tool always notes that the app has none.
echo "Warnings: $(/usr/bin/grep 'warning:' "$log" | /usr/bin/grep -vc appintentsmetadataprocessor || true)"
app=(build/ReleaseData/Build/Products/Release/*.app)
target="$HOME/Applications/${app[1]:t}"
if pgrep -f "$target/Contents/MacOS/" > /dev/null; then
  echo "${app[1]:t} is running. Quit it from its menu bar icon, then run this again."; exit 1
fi
rm -rf "$target"
ditto "$app[1]" "$target"
codesign --verify --strict "$target"
echo "Installed $target"
