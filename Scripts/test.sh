#!/bin/zsh
# Builds once, then runs the test groups at the same time.
# Pass "live" to also send two short prompts through your own Claude login.
set -uo pipefail
cd "${0:A:h}/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
common=(-project AskAll.xcodeproj -scheme AskAll -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData)
mkdir -p build/logs
if ! xcodebuild build-for-testing $common -quiet > build/logs/build.log 2>&1; then
  /usr/bin/grep -E '^/.*(error|warning):' build/logs/build.log | sort -u; exit 1
fi
groups=(SettingsTests,ApprovalTests,SettingsStoreTests TargetingTests,InvocationTests,HandoffTests,HistoryTests,MarkdownTests ParserTests,EngineTests)
if [[ "${1:-}" == live ]]; then export TEST_RUNNER_ASKALL_LIVE=1; groups+=(LiveTests); fi
pids=()
for group in $groups; do
  only=(); for suite in ${(s:,:)group}; do only+=(-only-testing:AskAllTests/$suite); done
  xcodebuild test-without-building $common $only > build/logs/$group.log 2>&1 &
  pids+=($!)
done
code=0
for i in {1..$#pids}; do
  wait ${pids[$i]} || code=1
  /usr/bin/grep -E '✘|Test run with|error:' build/logs/${groups[$i]}.log | sort -u | cut -c1-400
done
exit $code
