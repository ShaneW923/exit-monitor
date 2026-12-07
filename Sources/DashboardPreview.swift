#if DASHBOARD_RENDER
import AppKit
import SwiftUI

@MainActor
func renderDashboardPreviews() async {
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    app.appearance = NSAppearance(named: .darkAqua)
    let now = Date()
    let clock = DateFormatter()
    clock.dateFormat = "HH:mm:ss"
    let actions = DashboardActions(refresh: {}, measure: {}, notifications: {}, quit: {})
    for status in OverallStatus.allCases {
        let model = DashboardModel()
        var data = DashboardData()
        data.overall = status
        data.apply(entry: EntryState(selected: "工作代理", detected: "示例节点", connection: status == .disconnected ? .disconnected : .connected))
        data.measured = status == .wrongExit ? "203.0.113.8" : "203.0.113.10"
        data.expected = "203.0.113.10"
        data.exitStatus = status == .wrongExit ? "与设定不符" : "符合设定"
        data.exitTone = status == .wrongExit ? .danger : .good
        data.updateTime = clock.string(from: now)
        data.windowEnd = now
        data.interruptions = "2 次"
        data.exitChanges = "1 次"
        data.interruptedTime = "48 秒"
        data.longestInterruption = "30 秒"
        data.coverage = "已监测 30 分钟"
        let ranges: [(Double, Double, TimelineState)] = [
            (-1800, -1400, .matching), (-1400, -1370, .interrupted), (-1370, -900, .matching),
            (-900, -850, .wrongExit), (-850, -500, .matching), (-500, -482, .interrupted),
            (-482, -120, .matching), (-120, -108, .pending), (-108, 0, .matching),
        ]
        data.timeline = ranges.enumerated().map { index, range in
            let current: TimelineState = status == .wrongExit ? .wrongExit : (status == .interrupted ? .interrupted : range.2)
            return TimelineSegment(id: index, start: now.addingTimeInterval(range.0), end: now.addingTimeInterval(range.1), state: index == ranges.count - 1 ? current : range.2)
        }
        data.eventRows = [
            DashboardRow(id: "1", label: clock.string(from: now.addingTimeInterval(-60)), value: "出口已恢复：203.0.113.10"),
            DashboardRow(id: "2", label: clock.string(from: now.addingTimeInterval(-100)), value: "检测中断：连续两轮未确认出口"),
            DashboardRow(id: "3", label: clock.string(from: now.addingTimeInterval(-500)), value: "出口异常：实测 203.0.113.8，设定 203.0.113.10"),
        ]
        data.entryDetail = "HTTP 代理 · http://127.0.0.1:7890"
        data.isConfigured = status != .notConfigured
        model.data = data
        let setup = ConfigurationFormModel()
        setup.begin(configuration: nil)
        if status == .notConfigured { model.settingsVisible = true }
        let variants = status == .healthy ? [false, true] : [false]
        for scheme in (status == .healthy ? [ColorScheme.dark, .light] : [.dark]) {
        for events in variants {
            model.eventsVisible = events
            let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: MonitorDashboard.width, height: MonitorDashboard.preferredHeight),
                                  styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.isOpaque = false
            window.backgroundColor = .clear
            window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
            let host = NSHostingController(rootView: MonitorDashboard(model: model, actions: actions, settingsModel: setup).environment(\.colorScheme, scheme))
            window.contentViewController = host
            window.setContentSize(NSSize(width: MonitorDashboard.width, height: MonitorDashboard.preferredHeight))
            window.orderBack(nil)
            try? await Task.sleep(nanoseconds: 150_000_000)
            host.view.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            guard let bitmap = host.view.bitmapImageRepForCachingDisplay(in: host.view.bounds) else {
                fatalError("仪表盘预览渲染失败")
            }
            host.view.cacheDisplay(in: host.view.bounds, to: bitmap)
            guard let png = bitmap.representation(using: .png, properties: [:]) else { fatalError("PNG 编码失败") }
            window.orderOut(nil)
            let filename = "build/dashboard-\(status)\(events ? "-events" : "")\(scheme == .light ? "-light" : "").png"
            try! png.write(to: URL(fileURLWithPath: filename))
            print(filename)
        }
        }
    }
}
#endif
