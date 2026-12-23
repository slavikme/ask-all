#!/bin/zsh
# Builds the Release app for this Mac and installs it in ~/Applications.
# Signs with the certificate SIGN_IDENTITY names, and ad-hoc without one.
set -euo pipefail
source "${0:A:h}/common.sh"
build release build -configuration Release -destination "$here" -derivedDataPath build/ReleaseData \
  ONLY_ACTIVE_ARCH=YES CODE_SIGN_IDENTITY="${SIGN_IDENTITY:--}"
app=(build/ReleaseData/Build/Products/Release/*.app)
target="$HOME/Applications/${app[1]:t}"
if pgrep -f "$target/Contents/MacOS/" > /dev/null; then
  echo "${app[1]:t} is running. Quit it from its menu bar icon, then run this again."; exit 1
fi
mkdir -p "$HOME/Applications"
rm -rf "$target"
ditto "$app[1]" "$target"
codesign --verify --strict "$target"
echo "Installed $target"
