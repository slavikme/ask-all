#!/bin/zsh
# Draws every screen into a folder (default: docs/screenshots) with made-up content.
set -euo pipefail
cd "${0:A:h}/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
out="${1:-docs/screenshots}"; mkdir -p build/logs "$out"
xcodebuild build -project AskAll.xcodeproj -scheme AskAll -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath build/DerivedData -quiet > build/logs/app.log 2>&1 \
  || { /usr/bin/grep -E '^/.*(error|warning):' build/logs/app.log | sort -u; exit 1; }
app=(build/DerivedData/Build/Products/Debug/*.app/Contents/MacOS/*(.))
export ASKALL_HOME="$PWD/build/screenshot-home"
pids=()
for mode in light dark; do "$app[1]" --screenshots "$out" $mode & pids+=($!); done
for pid in $pids; do wait $pid; done
