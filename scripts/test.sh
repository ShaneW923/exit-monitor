#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
mkdir -p build/tests build/module-cache
xcrun swiftc -D SELF_TESTING -module-cache-path "$PWD/build/module-cache" -target "$(uname -m)-apple-macosx13.0" \
    Sources/*.swift Tests/*.swift -lsqlite3 -o build/tests/ExitMonitorTests
build/tests/ExitMonitorTests --self-test
