# Shared by the other scripts. Sourced, not run.
cd "${0:A:h}/.."
mkdir -p build/logs
# xcodebuild needs the full Xcode. Use the usual one when only the Command Line Tools are selected.
if [[ -z "${DEVELOPER_DIR:-}" && "$(xcode-select -p 2>/dev/null)" != *.app/* && -d /Applications/Xcode.app ]]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
project=(-project AskAll.xcodeproj -scheme AskAll)
here="platform=macOS,arch=$(uname -m)"

# build <log name> <xcodebuild arguments…>: prints only problems.
build() {
  local log="build/logs/$1.log"; shift
  xcodebuild $project "$@" > "$log" 2>&1 && return
  /usr/bin/grep -E '(error|warning):' "$log" | sort -u
  return 1
}
