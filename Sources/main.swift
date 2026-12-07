import AppKit
import Combine
import Darwin
import Foundation
import Network
import SwiftUI
import UserNotifications

let interval: TimeInterval = 10

private final class MonitorApp: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let worker = DispatchQueue(label: "monitor.work", qos: .utility, attributes: .concurrent)
    private let network = NWPathMonitor()
    private let notificationCenter = UNUserNotificationCenter.current()
    private let popover = NSPopover()
    private let dashboard = DashboardModel()
    private var hoverTimer: Timer?
    private var pointerWasInside = false
    private var hoverOpen: DispatchWorkItem?
    private var hoverClose: DispatchWorkItem?
    private var pinned = false
    private var panelClickMonitor: Any?
    private var outsideClickMonitor: Any?
    #if UI_TESTING
    private var testPointer: NSPoint? = .zero
    #endif
    #if DASHBOARD_PREVIEW
    private var previewWindow: NSWindow?
    #endif
    private let clock: DateFormatter = {
        let formatter = DateFormatter(); formatter.dateFormat = "HH:mm:ss"; return formatter
    }()
    private var item: NSStatusItem!
    private var timer: Timer?
    private let configurationStore: ConfigurationStore = {
        #if UI_TESTING
        if CommandLine.arguments.contains("--ui-self-test") {
            return ConfigurationStore(url: FileManager.default.temporaryDirectory
                .appendingPathComponent("exit-monitor-ui-" + UUID().uuidString).appendingPathComponent("configuration.json"))
        }
        #endif
        return ConfigurationStore()
    }()
    private let configurationForm = ConfigurationFormModel()
    private var configuration: MonitorConfiguration?
    private var state = MonitorState()
    private var settingsOnlyUITest = false
    private var history = StabilityHistory()
    private var snapshot: Snapshot?
    private var session = UUID().uuidString
    private var speed: String?
    private var speedRunning = false
    private var events: [MonitorEvent] = []
    private var probing = false
    private var generation = 0
    private var networkSeen = false
    private var due = Date.distantPast
    private var notificationsEnabled = false
    private static let eventKey = "exitMonitorEventsV1"

    func applicationDidFinishLaunching(_ notification: Notification) {
        var loadError: String?
        do { configuration = try configurationStore.load() }
        catch { loadError = "未能读取保存的配置，请重新设置。" }
        #if UI_TESTING
        if CommandLine.arguments.contains("--ui-self-test") {
            configuration = try! MonitorConfiguration(name: "示例连接", proxyAddress: "127.0.0.1:7890", expectedIP: "203.0.113.10").validated()
        }
        #endif
        configurationForm.begin(configuration: configuration)
        configurationForm.error = loadError
        dashboard.settingsVisible = configuration == nil
        loadHistory()
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "ExitMonitor"
        item.button?.target = self
        item.button?.action = #selector(toggleDashboard)
        let actions = DashboardActions(
            refresh: { [weak self] in self?.refresh() }, measure: { [weak self] in self?.measure() },
            notifications: { [weak self] in self?.enableNotifications() }, quit: { NSApp.terminate(nil) },
            configure: { [weak self] in self?.openConfiguration() },
            saveConfiguration: { [weak self] in self?.saveConfiguration($0) },
            cancelConfiguration: { [weak self] in self?.dashboard.settingsVisible = false }
        )
        popover.contentViewController = NSHostingController(rootView: MonitorDashboard(model: dashboard, actions: actions, settingsModel: configurationForm))
        popover.behavior = .applicationDefined
        popover.animates = false
        popover.delegate = self
        panelClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] event in
            #if UI_TESTING
            if self?.testPointer != nil { return event }
            #endif
            guard let self, self.popover.isShown else { return event }
            if event.type == .keyDown {
                if event.keyCode == 53 { self.popover.performClose(nil); return nil }
            } else if event.window === self.popover.contentViewController?.view.window {
                self.pinDashboard()
            } else if event.window !== self.item.button?.window { self.popover.performClose(nil) }
            return event
        }
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            #if UI_TESTING
            if self?.testPointer != nil { return }
            #endif
            self?.popover.performClose(nil)
        }
        resizeDashboard()
        publishDashboard()
        hoverTimer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.updatePointerPresence() }
        hoverTimer?.tolerance = 0.025
        if let hoverTimer { RunLoop.main.add(hoverTimer, forMode: .common) }
        #if UI_TESTING
        if CommandLine.arguments.contains("--ui-self-test") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in runDashboardTests() }
            return
        }
        #endif
        timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.tick() }
        if let timer { RunLoop.main.add(timer, forMode: .common) }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(onWake), name: NSWorkspace.didWakeNotification, object: nil)
        network.pathUpdateHandler = { [weak self] _ in
            DispatchQueue.main.async {
                guard let self else { return }
                if self.networkSeen { self.invalidate() }
                self.networkSeen = true
            }
        }
        network.start(queue: worker)
        updateNotifications()
        refresh()
        if configuration == nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.showDashboard(); self?.pinDashboard()
            }
        }
    }
    @objc private func toggleDashboard() {
        cancelHoverWork()
        if popover.isShown && pinned {
            popover.performClose(nil)
        } else {
            showDashboard()
            pinDashboard()
        }
    }

    private func pinDashboard() {
        pinned = true
        cancelHoverWork()
        NSApp.activate(ignoringOtherApps: true)
        popover.contentViewController?.view.window?.makeKey()
    }

    private func showDashboard() {
        guard let button = item.button, !popover.isShown else { return }
        publishDashboard()
        resizeDashboard()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        configureGlassWindow()
    }

    func popoverDidShow(_ notification: Notification) { configureGlassWindow() }

    private func configureGlassWindow() {
        guard let window = popover.contentViewController?.view.window else { return }
        window.isOpaque = false
        window.backgroundColor = .clear
    }

    private func updatePointerPresence() {
        let inside = pointerIsInsideDashboard()
        guard inside != pointerWasInside else { return }
        pointerWasInside = inside
        cancelHoverWork()
        if inside {
            // A drag across the menu bar should not open the panel.
            guard pointerButtons == 0 else {
                pointerWasInside = false
                return
            }
            scheduleHoverOpen()
        } else {
            scheduleHoverClose()
        }
    }

    private func scheduleHoverOpen() {
        cancelHoverWork()
        guard !popover.isShown else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.pointerIsInsideDashboard() else { return }
            self.showDashboard()
        }
        hoverOpen = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: work)
    }

    private func scheduleHoverClose() {
        guard popover.isShown, !pinned else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.pinned, !self.pointerIsInsideDashboard() else { return }
            if self.pointerButtons != 0 {
                self.scheduleHoverClose()
            } else {
                self.popover.performClose(nil)
            }
        }
        hoverClose = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32, execute: work)
    }

    private func pointerIsInsideDashboard() -> Bool {
        let pointer: NSPoint
        #if UI_TESTING
        pointer = testPointer ?? NSEvent.mouseLocation
        #else
        pointer = NSEvent.mouseLocation
        #endif
        if let rect = statusButtonScreenRect, rect.contains(pointer) { return true }
        return popover.isShown && (popover.contentViewController?.view.window?.frame.contains(pointer) ?? false)
    }

    private var pointerButtons: Int {
        #if UI_TESTING
        if testPointer != nil { return 0 }
        #endif
        return NSEvent.pressedMouseButtons
    }

    private var statusButtonScreenRect: NSRect? {
        if let button = item.button, let window = button.window, window.isVisible {
            return window.convertToScreen(button.convert(button.bounds, to: nil))
        }
        return nil
    }

    private func cancelHoverWork() {
        hoverOpen?.cancel()
        hoverClose?.cancel()
        hoverOpen = nil
        hoverClose = nil
    }

    func popoverDidClose(_ notification: Notification) {
        cancelHoverWork()
        pinned = false
        dashboard.closeDetails()
    }

    private var dashboardHeight: CGFloat {
        let screen = item?.button?.window?.screen ?? NSScreen.main
        return min(MonitorDashboard.preferredHeight, max(420, (screen?.visibleFrame.height ?? 800) - 30))
    }

    private func resizeDashboard() {
        let size = NSSize(width: MonitorDashboard.width, height: dashboardHeight)
        if let host = popover.contentViewController as? NSHostingController<MonitorDashboard> {
            var root = host.rootView
            root.height = size.height
            host.rootView = root
        }
        popover.contentViewController?.preferredContentSize = size
        popover.contentSize = size
    }

    func applicationWillTerminate(_ notification: Notification) {
        cancelHoverWork()
        hoverTimer?.invalidate()
        if let panelClickMonitor { NSEvent.removeMonitor(panelClickMonitor) }
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        #if UI_TESTING
        if CommandLine.arguments.contains("--ui-self-test") {
            try? FileManager.default.removeItem(at: configurationStore.url.deletingLastPathComponent())
        }
        #endif
    }

    #if UI_TESTING
    private func runDashboardTests() {
        setbuf(stdout, nil)
        func frame(_ name: String) -> NSRect {
            guard let view = DashboardGeometry.views[name], let window = view.window else {
                preconditionFailure("控件未挂载：\(name)")
            }
            return window.convertToScreen(view.convert(view.bounds, to: nil))
        }
        func checkLayout() {
            let controller = popover.contentViewController!
            controller.view.layoutSubtreeIfNeeded()
            let height = popover.contentSize.height
            precondition(abs(controller.view.fittingSize.height - height) < 1, "内容高度错误")
            let content = controller.view.window!.convertToScreen(controller.view.convert(controller.view.bounds, to: nil))
            let footer = frame("footer")
            precondition(abs(footer.minY - content.minY) < 1, "操作栏未固定在底部")
            var previousX = -CGFloat.infinity
            for name in ["quit", "notifications", "speed", "refresh"] {
                let button = frame(name)
                precondition(button.height > 0 && footer.contains(button), "操作按钮被裁切：\(name)")
                precondition(button.minX > previousX, "按钮顺序错误：\(name)")
                previousX = button.maxX
            }
            precondition(abs(frame("refresh").maxX - (content.maxX - 18)) < 2, "立即检测不在最右侧")
            precondition(abs(frame("quit").minX - (content.minX + 18)) < 2, "退出监控不在最左侧")
            precondition(frame("exit-card").maxX < frame("entry-card").minX, "出口卡必须在入口卡前面")
            for name in ["summary", "exit-card", "entry-card", "tabs", "content"] {
                precondition(content.contains(frame(name)) && !footer.intersects(frame(name)), "仪表盘区域被裁切或与底栏重叠：\(name)")
            }
            print("布局通过：\(Int(height)) 高，出口→入口，退出→通知→测速→检测")
        }
        Task { @MainActor [self] in
            func settle() async { try? await Task.sleep(nanoseconds: 600_000_000) }
            func buttonPoint() -> NSPoint {
                let rect = statusButtonScreenRect!
                return NSPoint(x: rect.midX, y: rect.midY)
            }
            testPointer = buttonPoint()
            await settle()
            precondition(popover.isShown && !pinned)
            dashboard.data.apply(entry: EntryState(selected: "示例节点", connection: .connected))
            dashboard.data.overall = .healthy
            await settle()
            checkLayout()
            for status in OverallStatus.allCases {
                dashboard.data.overall = status
                try? await Task.sleep(nanoseconds: 100_000_000)
                checkLayout()
            }
            configurationForm.begin(configuration: nil)
            dashboard.settingsVisible = true
            await settle()
            precondition(!configurationForm.canSave && !configurationForm.canProbe, "首次设置不能自动开始探测或保存空目标")
            precondition(abs(popover.contentViewController!.view.fittingSize.height - popover.contentSize.height) < 1, "设置页面被裁切")
            configurationForm.draft.proxyAddress = "127.0.0.1:7890"
            configurationForm.draft.expectedIP = "203.0.113.10"
            await settle()
            precondition(configurationForm.canSave, "有效配置应可保存")
            let previousConfiguration = configuration!
            settingsOnlyUITest = true
            configurationForm.draft.expectedIP = "invalid"
            saveConfiguration(configurationForm.draft)
            precondition(configuration == previousConfiguration && dashboard.settingsVisible, "无效配置不应覆盖当前监控")
            precondition(configurationForm.error != nil)
            configurationForm.draft.expectedIP = "203.0.113.20"
            saveConfiguration(configurationForm.draft)
            precondition(!dashboard.settingsVisible && configuration?.expectedIP == "203.0.113.20", "保存后应切换到新配置")
            let loaded = try! configurationStore.load()
            precondition(loaded == configuration, "保存内容与重载内容不一致")
            openConfiguration()
            precondition(configurationForm.draft == configuration && !configurationForm.isFirstRun, "再次打开应读取已保存设置")
            dashboard.settingsVisible = false
            settingsOnlyUITest = false
            await settle()
            checkLayout()
            dashboard.data.eventRows = (0..<30).map {
                DashboardRow(id: String($0), label: "18:30:00", value: "出口异常记录 \($0)：实测 IP 与设定出口不符，等待后续检测恢复。")
            }
            dashboard.toggleEvents()
            await settle()
            precondition(dashboard.eventsVisible)
            checkLayout()
            dashboard.toggleEvents()
            await settle()
            checkLayout()
            let host = popover.contentViewController as! NSHostingController<MonitorDashboard>
            var root = host.rootView
            root.height = 500
            host.rootView = root
            host.preferredContentSize = NSSize(width: MonitorDashboard.width, height: 500)
            popover.contentSize = host.preferredContentSize
            await settle()
            checkLayout()
            resizeDashboard()
            await settle()
            testPointer = NSPoint(x: -1000, y: -1000)
            await settle()
            precondition(!popover.isShown, "移出后应收起")
            testPointer = buttonPoint()
            await settle()
            precondition(popover.isShown, "再次悬停应可打开")
            toggleDashboard()
            testPointer = NSPoint(x: -1000, y: -1000)
            await settle()
            precondition(popover.isShown && pinned)
            toggleDashboard()
            await settle()
            precondition(!popover.isShown && !dashboard.eventsVisible)
            print("仪表盘 UI 回归通过：全部状态、卡片顺序、图表/事件切换、长列表、紧凑高度、按钮位置及悬停固定")
            NSApp.terminate(nil)
        }
    }
    #endif

    private func loadHistory() {
        guard let configuration else { history = StabilityHistory(); events = []; return }
        history = .load(monitorID: configuration.monitorID)
        if let data = UserDefaults.standard.data(forKey: Self.eventKey + "." + configuration.monitorID),
           let saved = try? JSONDecoder().decode([MonitorEvent].self, from: data) { events = saved }
        else { events = [] }
    }
    private func openConfiguration() {
        configurationForm.begin(configuration: configuration)
        dashboard.settingsVisible = true
    }
    private func saveConfiguration(_ draft: MonitorConfiguration) {
        do {
            let valid = try draft.validated()
            try configurationStore.save(valid)
            configuration = valid
            dashboard.settingsVisible = false
            generation += 1
            session = UUID().uuidString
            snapshot = nil
            state = MonitorState()
            speed = nil
            speedRunning = false
            due = .distantPast
            loadHistory()
            publishDashboard()
            refresh()
        } catch { configurationForm.error = error.localizedDescription }
    }

    @objc private func onWake() { invalidate() }
    private func invalidate() {
        generation += 1
        session = UUID().uuidString
        snapshot = nil
        state.invalidate()
        speed = nil
        speedRunning = false
        due = .distantPast
        publishDashboard()
        refresh()
    }
    private func tick() {
        guard configuration != nil else { return }
        if let snapshot, Date().timeIntervalSince(snapshot.date) > StabilityHistory.maximumGap {
            invalidate()
        } else if Date() >= due { refresh() }
    }
    private func refresh() {
        guard let configuration, !probing else { return }
        #if UI_TESTING
        if settingsOnlyUITest { publishDashboard(); return }
        #endif
        probing = true
        publishDashboard()
        let stamp = generation
        let started = Date()
        let sampleSession = session
        worker.async {
            let result = sample(configuration: configuration, executor: self.worker)
            DispatchQueue.main.async {
                self.probing = false
                guard stamp == self.generation else { self.refresh(); return }
                self.snapshot = result
                self.history.append(result, startedAt: started, session: sampleSession, expected: configuration.expectedIP)
                self.history.save(monitorID: configuration.monitorID)
                self.due = Date().addingTimeInterval(interval)
                for (message, alert) in self.state.accept(result, expected: configuration.expectedIP) { self.record(message, alert: alert) }
                self.publishDashboard()
            }
        }
    }
    private func measure() {
        guard let configuration, !speedRunning else { return }
        speedRunning = true
        speed = nil
        publishDashboard()
        let stamp = generation
        worker.async {
            let result = downloadSpeed(configuration: configuration)
            DispatchQueue.main.async {
                guard stamp == self.generation else { return }
                self.speedRunning = false
                self.speed = result
                self.publishDashboard()
            }
        }
    }
    private func updateNotifications() {
        notificationCenter.getNotificationSettings { [weak self] settings in
            DispatchQueue.main.async {
                self?.notificationsEnabled = [.authorized, .provisional].contains(settings.authorizationStatus)
                self?.publishDashboard()
            }
        }
    }
    private func enableNotifications() {
        notificationCenter.getNotificationSettings { [weak self] settings in
            if settings.authorizationStatus == .denied {
                DispatchQueue.main.async {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") { NSWorkspace.shared.open(url) }
                }
            } else {
                self?.notificationCenter.requestAuthorization(options: [.alert, .sound]) { _, _ in self?.updateNotifications() }
            }
        }
    }
    private func record(_ text: String, alert: Bool) {
        events.insert(MonitorEvent(date: Date(), text: text), at: 0)
        events = Array(events.prefix(100))
        if let data = try? JSONEncoder().encode(events) { if let configuration { UserDefaults.standard.set(data, forKey: Self.eventKey + "." + configuration.monitorID) } }
        guard alert else { return }
        NSSound.beep()
        if notificationsEnabled {
            let content = UNMutableNotificationContent()
            content.title = "IP 链路异常"
            content.body = text
            content.sound = .default
            notificationCenter.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)) { _ in }
        }
    }
    private func duration(_ seconds: TimeInterval) -> String {
        let value = Int(seconds.rounded())
        return value >= 60 ? "\(value / 60) 分 \(value % 60) 秒" : "\(value) 秒"
    }
    private func publishDashboard() {
        var data = DashboardData()
        data.isConfigured = configuration != nil
        data.expected = configuration?.expectedIP ?? "—"
        data.measured = state.observedIPs.isEmpty ? "—" : state.observedIPs.joined(separator: " / ")
        data.probing = probing
        data.measuring = speedRunning
        data.speed = speed
        data.notifications = notificationsEnabled
        if let snapshot {
            data.updateTime = clock.string(from: snapshot.date)
            data.apply(entry: snapshot.entry)
        }
        let routeAvailable = snapshot.map { $0.probes.contains { $0.ip != nil } ? EntryConnection.connected : .unavailable }
        data.overall = configuration == nil ? .notConfigured : OverallStatus.resolve(exit: state.status, entry: routeAvailable)
        switch state.status {
        case .checking: break
        case .matched: data.exitStatus = "符合设定"; data.exitTone = .good
        case .partial: data.exitStatus = "单站确认"; data.exitTone = .warning
        case .mismatch: data.exitStatus = "与设定不符"; data.exitTone = .danger
        case .pending: data.exitStatus = "本轮未确认"; data.exitTone = .warning
        case .unavailable: data.exitStatus = "检测中断"; data.exitTone = .danger
        }
        let now = Date()
        data.windowEnd = now
        data.timeline = history.timeline(at: now, activeSession: session)
        let summary = history.summary(at: now, activeSession: session)
        if summary.samples > 0 {
            data.interruptions = "\(summary.interruptions) 次"
            data.interruptedTime = duration(summary.interruptedSeconds)
            data.longestInterruption = duration(summary.longestSeconds)
            data.exitChanges = "\(summary.exitChanges) 次"
            data.coverage = "已监测 " + duration(summary.observedSeconds)
        }
        data.eventRows = events.prefix(30).enumerated().map {
            DashboardRow(id: String($0.offset), label: clock.string(from: $0.element.date), value: $0.element.text)
        }
        dashboard.data = data
        guard let button = item?.button else { return }
        switch data.overall {
        case .notConfigured: button.title = " 设置监控"
        case .healthy: button.title = " IP ✓"
        case .disconnected: button.title = " 未连接"
        case .partial: button.title = " IP 单站"
        case .wrongExit: button.title = " 出口异常"
        case .interrupted: button.title = " 检测中断"
        case .exitOnly: button.title = " 出口已确认"
        case .checking, .verifying: button.title = " 检测中"
        }
        button.image = NSImage(systemSymbolName: data.overall.symbol, accessibilityDescription: data.overall.title)
        button.imagePosition = .imageLeading
        button.toolTip = data.overall.title + "\n悬停查看，点击固定，再次点击收起"
        button.setAccessibilityLabel("IP 链路监控，" + data.overall.title)
    }
}

func printJSON<T: Encodable>(_ value: T) {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    if let data = try? encoder.encode(value) { print(String(decoding: data, as: UTF8.self)) }
}

func commandError(_ message: String) -> Never {
    fputs("Exit Monitor: " + message + "\n", stderr)
    exit(64)
}
func commandConfiguration() -> MonitorConfiguration {
    do {
        if let index = CommandLine.arguments.firstIndex(of: "--config") {
            guard index + 1 < CommandLine.arguments.count else { commandError("--config 需要配置文件路径") }
            return try ConfigurationStore.read(CommandLine.arguments[index + 1])
        }
        guard let configuration = try ConfigurationStore().load() else {
            commandError("请先在应用中完成设置，或使用 --config 指定配置文件")
        }
        return configuration
    } catch { commandError(error.localizedDescription) }
}

func startApplication() {
    let app = NSApplication.shared
    let delegate = MonitorApp()
    app.setActivationPolicy(.accessory)
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
}

switch CommandLine.arguments.dropFirst().first {
#if UI_TESTING
case "--ui-self-test": startApplication()
#endif
#if DASHBOARD_RENDER
case "--render-dashboard":
    let app = NSApplication.shared
    Task { @MainActor in await renderDashboardPreviews(); NSApp.terminate(nil) }
    app.run()
#endif
#if SELF_TESTING
case "--self-test": runMonitorTests()
case "--route-test": runLocalRouteTests()
#endif
case "--check":
    printJSON(sample(configuration: commandConfiguration(), executor: .global(qos: .utility)))
case "--speed": print(downloadSpeed(configuration: commandConfiguration()))
case "--stability": printJSON(StabilityHistory.load(monitorID: commandConfiguration().monitorID).summary())
case "--configure":
    guard CommandLine.arguments.count == 3 else { commandError("用法：--configure 配置文件.json") }
    do {
        try ConfigurationStore().save(ConfigurationStore.read(CommandLine.arguments[2]))
        print("配置已保存")
    } catch { commandError(error.localizedDescription) }
case "--version": print("Exit Monitor 2.0.0")
case "--help":
    print("""
    Exit Monitor — macOS 出口监控
    无参数：启动菜单栏应用，首次使用时显示设置
    --check [--config FILE]       检测指定连接的公网 IPv4
    --speed [--config FILE]       手动下载采样
    --stability [--config FILE]   读取该连接的最近30分钟统计
    --configure FILE             保存配置，不发送检测请求
    --version                    显示版本
    """)
case nil: startApplication()
default: commandError("未知参数；使用 --help 查看用法")
}
