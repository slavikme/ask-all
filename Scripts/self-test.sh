#!/bin/zsh
# Opens the real panel for a few seconds with made-up providers and operates it.
set -euo pipefail
cd "${0:A:h}/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
mkdir -p build/logs
xcodebuild build -project AskAll.xcodeproj -scheme AskAll -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath build/DerivedData -quiet > build/logs/app.log 2>&1 \
  || { /usr/bin/grep -E '^/.*(error|warning):' build/logs/app.log | sort -u; exit 1; }
app=(build/DerivedData/Build/Products/Debug/*.app/Contents/MacOS/*(.))
home=$(mktemp -d)
trap 'rm -rf "$home"' EXIT
ASKALL_HOME="$home" perl -e 'alarm 50; exec @ARGV' "$app[1]" --self-test build/self-test
