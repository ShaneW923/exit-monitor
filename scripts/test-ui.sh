#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
test_app="$PWD/build/交互验收.app"
mkdir -p "$test_app/Contents/MacOS"
cp Sources/Info.plist "$test_app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier local.exitmonitor.ui-tests' "$test_app/Contents/Info.plist"
xcrun swiftc -D UI_TESTING -module-cache-path "$PWD/build/module-cache" -target $(uname -m)-apple-macosx13.0 \
    Sources/*.swift -lsqlite3 -o "$test_app/Contents/MacOS/ExitMonitor"
codesign --force --sign - "$test_app"
if [[ "${1:-}" == "--build-only" ]]; then exit 0; fi
"$test_app/Contents/MacOS/ExitMonitor" --ui-self-test
