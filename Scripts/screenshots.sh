#!/bin/zsh
# Draws every screen into a folder (default: docs/screenshots) with made-up content.
set -euo pipefail
source "${0:A:h}/common.sh"
out="${1:-docs/screenshots}"; mkdir -p "$out"
build app build -destination "$here" -derivedDataPath build/DerivedData
app=(build/DerivedData/Build/Products/Debug/*.app/Contents/MacOS/*(.))
export ASKALL_HOME="$PWD/build/screenshot-home"
pids=()
for mode in light dark; do "$app[1]" --screenshots "$out" $mode & pids+=($!); done
for pid in $pids; do wait $pid; done
