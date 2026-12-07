#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
app_path="$PWD/build/Exit Monitor.app"
mkdir -p "$app_path/Contents/MacOS" "$PWD/build/module-cache" "$PWD/build/bin"
cp Sources/Info.plist "$app_path/Contents/Info.plist"
task_archs=("$(uname -m)")
if [[ "${1:-}" == "--universal" ]]; then task_archs=(arm64 x86_64); fi
binary_paths=()
for task_arch in "${task_archs[@]}"; do
    binary_path="$PWD/build/bin/ExitMonitor-$task_arch"
    xcrun swiftc -O -module-cache-path "$PWD/build/module-cache" -target "$task_arch-apple-macosx13.0" \
        Sources/*.swift -lsqlite3 -o "$binary_path"
    binary_paths+=("$binary_path")
done
if (( ${#binary_paths[@]} == 1 )); then
    cp "${binary_paths[1]}" "$app_path/Contents/MacOS/ExitMonitor"
else
    xcrun lipo -create "${binary_paths[@]}" -output "$app_path/Contents/MacOS/ExitMonitor"
fi
codesign --force --sign - "$app_path"
codesign --verify --deep --strict "$app_path"
echo "构建完成：$app_path"
