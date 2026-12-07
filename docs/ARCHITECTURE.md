# 结构与测试

## 核心对象

一份 `MonitorConfiguration` 描述一个监控对象：连接名称、检测路径、预期 IPv4，以及默认关闭的客户端信息来源。

检测路径通过显式 curl 参数选择。HTTP 和 SOCKS5 都覆盖环境代理变量；系统路由模式明确不使用 HTTP/SOCKS 代理。探测只读取外部服务看到的出口，不控制路由。

| 文件 | 职责 |
| --- | --- |
| Configuration.swift | 配置规范化、校验、原子保存及监控标识 |
| ConfigurationView.swift | 首次设置、明确确认检测到的 IP、设置界面 |
| Networking.swift | 受限时长的进程执行、出口探测及手动测速 |
| MonitorModel.swift | 报警去重、恢复、中断统计和时间轴分段 |
| EntryMonitor.swift | 默认关闭的西瓜客户端信息适配器 |
| Dashboard.swift | 仪表盘、玻璃样式、设置入口 |
| main.swift | App 生命周期、任务代次、通知及 CLI |

监控标识由规范化后的路径和预期 IP 计算。名字和可选信息来源不参与标识。历史与事件存储按此标识隔离，切换设置时旧请求结果不能写入新配置。

## 证据边界

- 客户端进程存在不等于已连接；识别不到也不等于未连接。
- 可选客户端信息不会影响核心出口状态与报警。
- 中断按两轮失败估算；未采样区间留空，持续异常不按每轮重复计次。
- 当前只支持固定 IPv4、单个活动配置。多目标、IPv6和应用会话检查需要单独设计。

## 验证

`scripts/test.sh` 执行纯配置和状态回归。覆盖配置拒绝、凭据地址拒绝、原子持久化、配置间统计隔离、基准显式确认、过期检测拒绝、进程超时、报警、中断时长、休眠/重启与时间轴。

`python3 scripts/test-local-routes.py` 在执行 `scripts/test.sh` 后启动回环 HTTP / SOCKS5 测试服务，验证真实 curl 请求走指定路径、SOCKS5 域名由代理处理、环境代理变量不会改道；不请求互联网。

`swift test` 使用同一组回归函数，需要包含 XCTest 的完整 Xcode 工具链。仅安装 Command Line Tools 时可用 `scripts/test.sh` 运行同一组回归；`swift build` 不依赖 XCTest。

`scripts/test-ui.sh` 需要已登录的 macOS 窗口服务，检查首次设置和仪表盘布局、事件长列表、紧凑高度、按钮顺序及悬停控制逻辑。它注入坐标并隔离真实鼠标输入，不能代替实际鼠标验收。

`scripts/render-preview.sh` 使用示例数据生成深浅色仪表盘与设置预览，不读取真实网络出口或账户信息。
