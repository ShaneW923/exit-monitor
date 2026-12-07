# Exit Monitor

A macOS menu bar app that checks whether a selected connection keeps using the expected public IPv4 address. It alerts on unexpected exits or sustained probe failures and shows a 30-minute timeline.

[中文文档](README.md)

Requires macOS 13+ and Swift 5.9+. The current UI is in Simplified Chinese.

```sh
scripts/test.sh
scripts/build.sh
open "build/Exit Monitor.app"
```

Use `scripts/build.sh --universal` for Apple Silicon + Intel. `swift build` is also supported; `swift test` requires a toolchain with XCTest, such as full Xcode. The standalone regression script works with Command Line Tools. Use the `.app` bundle for the desktop app and system notifications.

On first launch, name the connection, choose HTTP proxy / SOCKS5 proxy / current system route, and enter the expected IPv4. You may probe the connection first, then explicitly confirm the detected IP before saving it as expected.

The system-route option bypasses HTTP/SOCKS proxy settings and follows OS routing, which may still include a VPN/TUN. Results describe the probe path, not the routing of every application. No accelerator integration is required. Optional Xigua client metadata is disabled by default and is never required for exit checks or alerts.

Only one active configuration and IPv4 are supported in this release. Proxy authentication, IPv6, leak detection and per-application route verification are outside this version's scope.

Configuration is stored locally in `~/Library/Application Support/ExitMonitor/configuration.json`. Histories are separated by connection and expected IP. No telemetry or cloud sync is included. Probes contact Cloudflare and ipify; manual speed sampling contacts Cloudflare.

Local builds are ad-hoc signed, not Developer ID signed or notarized. See [release notes](docs/RELEASING.md) before distributing binaries. Example IPs in [Examples](Examples) are documentation addresses and must be replaced.

[Contribution guide](CONTRIBUTING.md) · [MIT License](LICENSE)

[Local validation and limitations](docs/VALIDATION.md)

[Manual acceptance checklist (Chinese)](docs/ACCEPTANCE.md)
