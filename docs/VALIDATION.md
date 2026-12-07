# 本地验证记录

日期：2026-12-07。环境：Apple Silicon macOS，Apple Command Line Tools，Swift 6.1。

## 已通过

- 独立回归脚本：配置校验与规范化、配置文件原子保存和重载、文件权限、配置之间的统计隔离、检测 IP 的显式确认、过期结果拒绝、出口报警去重及恢复、中断次数和时长、时间轴空白区间。
- 本地路由集成：真实 curl 请求经回环 HTTP / SOCKS5 测试代理，验证 SOCKS5 代理端域名解析及覆盖环境代理变量；当前路由模式明确绕过 HTTP/SOCKS 代理。
- 原生窗口集成：空配置不能开始监控，无效保存不会覆盖活动配置，有效保存后能重载；仪表盘各状态、长事件列表、较矮面板、卡片顺序、固定操作栏与悬停控制逻辑。
- 深浅色仪表盘和首次设置页面已渲染检查；公开图片使用文档示例 IP。
- Swift Package Manager 的 `swift build`。
- [GitHub Actions 首次完整验收](https://github.com/ShaneW923/exit-monitor/actions/runs/47835995218)：核心回归、回环 HTTP/SOCKS5 集成、完整 Xcode 的 `swift test` 和 macOS 应用构建均通过；受测提交 `e0df5d6`。
- 原生 `.app` 的 arm64 / x86_64 Universal 编译及 ad-hoc 签名验证。
- 从源码压缩包解压到独立目录，再运行回归脚本和原生应用构建。
- 两个发布压缩包的完整性、源码包的文件清单和脚本可执行权限、公开文档本地链接。
- 根据用户本机已有配置，实际出口探测能取得两个来源的结果；个人配置未写入源码、示例或公开图片。

## 尚未完成或有限制

- 本机未安装完整 Xcode，`swift test` 因缺少 XCTest 无法运行；同一组测试已分别通过本机独立脚本和远端完整 Xcode 环境运行。
- Intel 版本已交叉编译，尚未进行 Intel Mac 实机运行验收。
- UI 集成使用注入坐标，不能代替每台设备上的真实鼠标与通知授权操作验收。
- 开发构建只有 ad-hoc 签名，尚未 Developer ID 签名或 Apple 公证。
- 源码已公开至 [ShaneW923/exit-monitor](https://github.com/ShaneW923/exit-monitor)；未公开发布二进制 Release。
- 远端自动检查的当前结果见 [GitHub Actions](https://github.com/ShaneW923/exit-monitor/actions/workflows/ci.yml)。
- 用户实际桌面验收仍需按 [手动验收清单](ACCEPTANCE.md) 执行。
