import Foundation
#if !SELF_TESTING
@testable import ExitMonitor
#endif

func runMonitorTests() {
    let expected = "203.0.113.10"
    func fixture(_ ips: [String?], entry: EntryState = EntryState()) -> Snapshot {
        Snapshot(probes: ips.enumerated().map { Probe(name: "source\($0.offset)", ip: $0.element, error: $0.element == nil ? "超时" : nil) },
                 entry: entry, date: Date())
    }
    var state = MonitorState()
    assert(state.accept(fixture([expected, expected]), expected: expected).isEmpty)
    assert(state.status == .matched)
    assert(state.accept(fixture([expected, nil]), expected: expected).isEmpty && state.status == .partial)
    assert(state.accept(fixture([expected, "192.0.2.1"]), expected: expected).filter(\.1).count == 1)
    assert(state.accept(fixture([expected, "192.0.2.1"]), expected: expected).isEmpty)
    assert(state.accept(fixture([expected, expected]), expected: expected).first?.1 == false)
    assert(state.accept(fixture([nil, nil]), expected: expected).isEmpty && state.status == .pending)
    assert(state.accept(fixture([nil, nil]), expected: expected).filter(\.1).count == 1 && state.status == .unavailable)
    assert(state.accept(fixture([nil, nil]), expected: expected).isEmpty)
    assert(state.accept(fixture([expected, expected]), expected: expected).first?.1 == false)
    let base = Date(timeIntervalSince1970: 10_000)
    func round(_ time: Double, missing: Bool = false, wrong: Bool = false, session: String = "s") -> SampleRound {
        SampleRound(startedAt: base.addingTimeInterval(time), completedAt: base.addingTimeInterval(time + 2),
                    session: session, unknown: missing, wrongExit: wrong)
    }
    func history(_ rows: [SampleRound]) -> StabilityHistory {
        var value = StabilityHistory(); rows.forEach { value.append($0) }; return value
    }
    let transient = history([round(0), round(12, missing: true), round(24)])
    assert(transient.summary(at: base.addingTimeInterval(30)).interruptions == 0)
    let outage = history([round(0), round(12, missing: true), round(24, missing: true), round(36, missing: true), round(48)])
    let summary = outage.summary(at: base.addingTimeInterval(60))
    assert(summary.interruptions == 1 && summary.interruptedSeconds == 38 && summary.longestSeconds == 38)
    let wrong = history([round(0, wrong: true), round(12, wrong: true), round(24), round(36, wrong: true), round(48)])
    assert(wrong.summary(at: base.addingTimeInterval(60)).exitChanges == 2)
    let uncertainBetweenErrors = history([round(0, wrong: true), round(12, missing: true), round(24, wrong: true), round(36)])
    assert(uncertainBetweenErrors.summary(at: base.addingTimeInterval(45)).exitChanges == 1)
    let gap = history([round(0), round(12, missing: true), round(24, missing: true), round(180)])
    assert(gap.summary(at: base.addingTimeInterval(190)).interruptedSeconds == 14)
    let restart = history([round(0, missing: true), round(12, missing: true, session: "new")])
    assert(restart.summary(at: base.addingTimeInterval(20)).interruptions == 0)
    let active = history([round(0, missing: true), round(12, missing: true)])
    assert(active.summary(at: base.addingTimeInterval(20), activeSession: "s").interruptedSeconds == 20)
    assert(active.summary(at: base.addingTimeInterval(20)).interruptedSeconds == 14)
    assert(active.summary(at: base.addingTimeInterval(200), activeSession: "s").interruptedSeconds == 14)
    let clipped = history([round(180, missing: true), round(192, missing: true), round(204, missing: true), round(216)])
    assert(clipped.summary(at: base.addingTimeInterval(2000)).interruptedSeconds == 18)
    assert(clipped.summary(at: base.addingTimeInterval(2000)).interruptions == 1)
    assert(clipped.summary(at: base.addingTimeInterval(3000)).samples == 0)

    let live = """
    ,state,
    FlClashCore.123,,
    tcp4 127.0.0.1:7897<->*:*,Listen,
    tcp4 192.168.1.7:52000<->203.0.113.1:41002,Established,
    """
    let names = ["41002": "示例节点02", "41003": "示例节点03"]
    let liveResult = CoreObservation.parse(live, ports: [7897], names: names)
    assert(liveResult.connected && liveResult.detected == "示例节点02 · 203.0.113.1:41002")
    let tun = "tcp4 198.18.0.1:49172<->*:*,Listen,"
    assert(CoreObservation.parse(tun, ports: [7897], names: names).connected)
    let controlOnly = "tcp4 127.0.0.1:9090<->*:*,Listen,"
    assert(!CoreObservation.parse(controlOnly, ports: [7897], names: names).connected)
    assert(!CoreObservation.parse("FlClashCore.123,,", ports: [7897], names: names).connected)
    let ambiguous = live + "\ntcp4 192.168.1.7:52001<->203.0.113.2:41003,Established,"
    assert(CoreObservation.parse(ambiguous, ports: [7897], names: names).detected == nil)
    let unknown = CoreObservation.parse(tun, ports: [7897], names: names)
    assert(unknown.connected && unknown.detected == nil)
    var display = DashboardData()
    display.apply(entry: EntryState(selected: "示例节点02", connection: .connected))
    assert(display.entryStatus == "已连接" && display.selectedEntry == "示例节点02" && display.actualEntry == "—")
    display.apply(entry: EntryState(selected: "示例节点02", detected: "参考", connection: .disconnected))
    assert(display.entryStatus == "未连接" && display.selectedEntry == "示例节点02" && display.actualEntry == "—")
    display.apply(entry: EntryState(selected: "示例节点02"))
    assert(display.entryStatus == "—" && display.actualEntry == "—")
    assert(OverallStatus.resolve(exit: .matched, entry: .connected) == .healthy)
    assert(OverallStatus.resolve(exit: .matched, entry: .disconnected) == .disconnected)
    assert(OverallStatus.resolve(exit: .matched, entry: .unavailable) == .exitOnly)
    assert(OverallStatus.resolve(exit: .partial, entry: .connected) == .partial)
    assert(OverallStatus.resolve(exit: .mismatch, entry: .disconnected) == .wrongExit)
    assert(OverallStatus.resolve(exit: .unavailable, entry: .connected) == .interrupted)
    assert(OverallStatus.resolve(exit: .pending, entry: .connected) == .verifying)
    assert(OverallStatus.resolve(exit: .checking, entry: nil) == .checking)
    let transientTimeline = transient.timeline(at: base.addingTimeInterval(30))
    assert(transientTimeline.filter { $0.state == .pending }.count == 1)
    assert(!transientTimeline.contains { $0.state == .interrupted })
    let outageTimeline = outage.timeline(at: base.addingTimeInterval(60))
    assert(outageTimeline.filter { $0.state == .interrupted }.count == 3)
    let gapTimeline = gap.timeline(at: base.addingTimeInterval(190))
    assert(!gapTimeline.contains { $0.start < base.addingTimeInterval(100) && $0.end > base.addingTimeInterval(100) })
    assert(active.timeline(at: base.addingTimeInterval(20), activeSession: "s").last?.end == base.addingTimeInterval(20))
    assert(active.timeline(at: base.addingTimeInterval(20)).last?.end == base.addingTimeInterval(14))
    assert(clipped.timeline(at: base.addingTimeInterval(2000)).allSatisfy { $0.start >= base.addingTimeInterval(200) })
    assert(StabilityHistory().timeline().isEmpty)
    assert(run("/bin/sleep", ["3"], timeout: 0.05).code != 0)
    do {
        let basic = try MonitorConfiguration(name: " 工作代理 ", proxyAddress: "LOCALHOST:7890/", expectedIP: " 203.0.113.10 ").validated()
        assert(basic.name == "工作代理" && basic.proxyAddress == "http://localhost:7890" && basic.expectedIP == "203.0.113.10")
        let socks = try MonitorConfiguration(route: .socks5Proxy, proxyAddress: "socks5://localhost:1080", expectedIP: expected).validated()
        assert(socks.proxyAddress == "socks5h://localhost:1080")
        assert(socks.curlRouteArguments() == ["--proxy", socks.proxyAddress, "--noproxy", ""])
        let direct = try MonitorConfiguration(route: .systemRoute, proxyAddress: "ignored", expectedIP: expected).validated()
        assert(direct.proxyAddress.isEmpty && direct.curlRouteArguments() == ["--proxy", "", "--noproxy", "*"])
        for bad in ["", "127.0.0.1", "127.0.0.1:0", "127.0.0.1:65536", "http://user:password@localhost:80", "localhost:80/path", "localhost:80?token=x", "socks5://localhost:1080"] {
            assert((try? MonitorConfiguration(proxyAddress: bad, expectedIP: expected).validated()) == nil)
        }
        assert((try? MonitorConfiguration(proxyAddress: "localhost:80").validated()) == nil)
        assert((try? MonitorConfiguration(proxyAddress: "localhost:80").validated(requireExpectedIP: false)) != nil)
        assert(IPv4Address.normalized("203.0.113.10\0untrusted") == nil)
        assert(IPv4Address.normalized("999.1.2.3") == nil)
        var renamed = basic
        renamed.name = "另一名称"; renamed.clientIntegration = .xigua
        assert(renamed.monitorID == basic.monitorID)
        renamed.expectedIP = "203.0.113.20"
        assert(renamed.monitorID != basic.monitorID)
        var differentRoute = basic
        differentRoute.proxyAddress = "http://localhost:7891"
        assert(differentRoute.monitorID != basic.monitorID)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("exit-monitor-tests-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ConfigurationStore(url: folder.appendingPathComponent("configuration.json"))
        let emptyStored = try store.load()
        assert(emptyStored == nil)
        try store.save(basic)
        let stored = try store.load()
        assert(stored == basic)
        let permissions = try FileManager.default.attributesOfItem(atPath: store.url.path)[.posixPermissions] as? NSNumber
        assert(permissions?.intValue == 0o600)
        let sampleJSON = Data("{\"route\":\"httpProxy\",\"proxyAddress\":\"localhost:7890\",\"expectedIP\":\"203.0.113.10\"}".utf8)
        let decoded = try JSONDecoder().decode(MonitorConfiguration.self, from: sampleJSON).validated()
        assert(decoded.clientIntegration == .none)
        let suite = "local.exitmonitor.tests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        outage.save(monitorID: basic.monitorID, defaults: defaults)
        assert(StabilityHistory.load(monitorID: differentRoute.monitorID, at: base.addingTimeInterval(60), defaults: defaults).rounds.isEmpty)
        assert(StabilityHistory.load(monitorID: basic.monitorID, at: base.addingTimeInterval(60), defaults: defaults).rounds.count == 5)
        let form = ConfigurationFormModel()
        form.draft = basic
        let newExit = fixture(["203.0.113.20", "203.0.113.20"])
        form.acceptProbe(newExit, generation: 0, routeIdentity: basic.routeIdentity)
        assert(form.canUseCandidate && form.draft.expectedIP == basic.expectedIP)
        form.useCandidate()
        assert(form.draft.expectedIP == "203.0.113.20")
        form.draft.proxyAddress = "http://localhost:7892"
        form.draft.expectedIP = expected
        form.useCandidate()
        assert(form.draft.expectedIP == expected && !form.canUseCandidate)
        form.invalidateProbe()
        form.acceptProbe(newExit, generation: 0, routeIdentity: form.draft.routeIdentity)
        assert(form.candidateIP == nil)
        let conflict = ConfigurationFormModel()
        conflict.draft = basic
        conflict.acceptProbe(fixture([expected, "203.0.113.20"]), generation: 0, routeIdentity: basic.routeIdentity)
        assert(conflict.candidateIP == nil && !conflict.canUseCandidate)
    } catch { preconditionFailure("配置回归失败：\(error)") }
    print("回归测试通过：配置校验与持久化、路由隔离、显式基准确认、过期检测拒绝、出口报警与统计、状态与图表")
}
