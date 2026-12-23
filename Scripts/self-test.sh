#!/bin/zsh
# Opens the real panel for some seconds with made-up providers and operates it. Don't type meanwhile.
set -euo pipefail
source "${0:A:h}/common.sh"
build app build -destination "$here" -derivedDataPath build/DerivedData
app=(build/DerivedData/Build/Products/Debug/*.app/Contents/MacOS/*(.))
home=$(mktemp -d)
trap 'rm -rf "$home"' EXIT
ASKALL_HOME="$home" perl -e 'alarm 50; exec @ARGV' "$app[1]" --self-test build/self-test
