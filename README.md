# Exit Monitor · 出口监控

一个 macOS 菜单栏工具，持续检查指定连接的公网 IPv4 是否符合预期，在出口偏离或持续检测失败时提醒，并展示最近 30 分钟的稳定性。

[English](README.en.md) · [手动验收](docs/ACCEPTANCE.md) · [配置示例](Examples/configuration.json) · [贡献指南](CONTRIBUTING.md)

![仪表盘示例数据](docs/images/dashboard-dark.png)

## 适合什么场景

- 使用固定出口的代理，想知道出口是否跑偏。
- 入口节点可以切换，但最终落地 IP 需要保持不变。
- 想在菜单栏查看指定连接最近的中断、恢复和出口变化。

不依赖特定加速器。客户端的节点信息是可选补充，读取不到不会阻止出口监控。

## 开始使用

需要 macOS 13 或更新版本。已在 Apple Silicon 验证；构建脚本可生成包含 Intel 的 Universal 二进制，Intel 实机运行尚未验收。

首次打开会显示设置：

1. 填写连接名称，选择 HTTP 代理、SOCKS5 代理或当前网络路由。
2. 填写自己的代理主机和端口；可以点击「检测当前出口」。
3. 手动填写预期 IPv4，或确认检测结果正确后点击「使用这个 IP」，再保存并开始监控。

[查看首次设置界面](docs/images/setup.png) · [按步骤手动验收](docs/ACCEPTANCE.md)。

不会自动把检测到的任意 IP 当作正常标准。未配置时不在后台发送探测请求。之后可从仪表盘右上角齿轮修改设置。

下载测速为手动操作，每次最多约 1 MB。系统通知需用户主动授权。

## 构建

安装 Apple Command Line Tools 或 Xcode，使用 Swift 5.9+：

```sh
scripts/test.sh
scripts/build.sh
open "build/Exit Monitor.app"
```

构建 Universal 应用：

```sh
scripts/build.sh --universal
```

使用完整 Xcode（包含 XCTest）时，也可用 Swift Package Manager：

```sh
swift test
swift build
```

菜单栏应用请使用 `.app` 构建，以便正确识别应用身份及系统通知。SwiftPM 产物可用于 CLI 检测和开发测试。

当前本地构建为 ad-hoc 签名开发版，未使用 Developer ID 签名或 Apple 公证。正式分发前可按 [发布说明](docs/RELEASING.md) 完成签名、公证和 GitHub Release；本文不保证下载的开发构建能直接通过 Gatekeeper。

## 检测范围

| 方式 | 检测请求如何发出 |
| --- | --- |
| HTTP 代理 | 明确经用户填写的 HTTP 代理发出 |
| SOCKS5 代理 | 明确经用户填写的 SOCKS5 代理发出，DNS 由代理处理 |
| 当前网络路由 | 不使用 HTTP/SOCKS 代理；遵循操作系统网络路由，仍可能经过 VPN/TUN |

「当前网络路由」不会自动继承 macOS 的 HTTP/SOCKS 代理设置。每条探测结果只说明这条检测路径的出口，不代表浏览器或其他应用的流量都经过相同路径。

初版检查 IPv4 和一个活动配置，不支持代理账号密码、IPv6、多连接并行监控、DNS/WebRTC 泄漏或应用会话验证。它不会修改代理、节点、路由或防火墙。

## 提醒和统计

- Cloudflare 与 ipify 并行探测；任一来源返回不同于预期的 IP 即提醒。
- 一站确认、另一站无有效结果时显示单站确认。
- 连续两轮都无有效出口，计一次检测中断并提醒；恢复前不逐轮重复计次。
- 同一持续出口异常去重提醒，恢复后记录恢复事件。
- 记录最近 30 分钟中断次数、累计时长、最长一次与出口异常次数。
- 休眠、退出或较长采样缺口留空，不将未采样时间画成正常。
- 每轮完成后约 10 秒启动下一轮。中断时长按采样估算，不是逐包丢包率。
- 连接路径或预期 IP 改变时，历史按配置隔离；仅修改名称不重置同一路径的统计。

## 可选客户端信息

在设置中展开「可选客户端信息」，可选择读取西瓜加速的节点选择和连接参考。默认关闭。

此适配器依赖当前客户端的本地配置格式，版本变化可能导致读取失败；失败时显示占位，不影响核心探测与报警。通用模式只显示用户设置的连接名称与检测方式，不读取第三方客户端文件或进程信息。

## 数据与网络请求

配置保存在 `~/Library/Application Support/ExitMonitor/configuration.json`，历史和事件按连接标识保存在应用的本机偏好设置中。

默认探测服务是 `www.cloudflare.com/cdn-cgi/trace` 和 `api.ipify.org`。这些服务会看到探测请求的出口 IP。手动测速请求 `speed.cloudflare.com`。没有独立遥测、账户登录或云同步。

设置中选择西瓜适配器后，才会读取其本机节点配置并查询该内核的连接状态；不会访问账户令牌字段或修改客户端配置。

## CLI

示例中的 `203.0.113.10` 是文档地址，使用前请替换为自己的预期出口。

```sh
"build/Exit Monitor.app/Contents/MacOS/ExitMonitor" --check --config Examples/configuration.json
"build/Exit Monitor.app/Contents/MacOS/ExitMonitor" --configure path/to/my-configuration.json
"build/Exit Monitor.app/Contents/MacOS/ExitMonitor" --stability
```

`--config` 只为当前 CLI 操作指定配置；`--configure` 才会保存到应用。保存本身不会发送探测请求；已运行的实例需重启才能载入 CLI 保存的配置。

## 开发与许可

[验证记录与限制](docs/VALIDATION.md) · [架构与测试](docs/ARCHITECTURE.md) · [发布说明](docs/RELEASING.md) · [MIT License](LICENSE)
