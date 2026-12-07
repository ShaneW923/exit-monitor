#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
preview_app="$PWD/build/布局预览.app"
mkdir -p "$preview_app/Contents/MacOS"
cp Sources/Info.plist "$preview_app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier local.exitmonitor.preview' "$preview_app/Contents/Info.plist"
xcrun swiftc -D DASHBOARD_RENDER -module-cache-path "$PWD/build/module-cache" -target $(uname -m)-apple-macosx13.0 \
    Sources/*.swift -lsqlite3 -o "$preview_app/Contents/MacOS/ExitMonitor"
codesign --force --sign - "$preview_app"
if [[ "${1:-}" == "--build-only" ]]; then exit 0; fi
"$preview_app/Contents/MacOS/ExitMonitor" --render-dashboard
