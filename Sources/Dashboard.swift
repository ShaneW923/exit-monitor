import Charts
import SwiftUI

enum DashboardStyle {
    static let blue = Color(red: 0.27, green: 0.57, blue: 1)
    static let cyan = Color(red: 0.35, green: 0.77, blue: 1)
}

// A real native backdrop, so the desktop behind the popover is blurred.
struct DashboardBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

struct DashboardGlass: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var body: some View {
        ZStack {
            if reduceTransparency {
                (scheme == .dark ? Color(red: 0.055, green: 0.085, blue: 0.15) : Color(red: 0.92, green: 0.96, blue: 1))
            } else {
                DashboardBackdrop()
                (scheme == .dark ? Color(red: 0.035, green: 0.065, blue: 0.13).opacity(0.52) : Color.white.opacity(0.42))
            }
            LinearGradient(colors: [DashboardStyle.blue.opacity(scheme == .dark ? 0.16 : 0.11), .clear, DashboardStyle.cyan.opacity(0.06)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [DashboardStyle.blue.opacity(0.15), .clear], center: .topLeading, startRadius: 0, endRadius: 360)
            LinearGradient(colors: [.white.opacity(scheme == .dark ? 0.055 : 0.32), .clear], startPoint: .top, endPoint: .center)
        }.allowsHitTesting(false)
    }
}

struct GlassCardSurface: View {
    @Environment(\.colorScheme) private var scheme
    var radius: CGFloat = 16
    var body: some View {
        RoundedRectangle(cornerRadius: radius)
            .fill(LinearGradient(colors: [.white.opacity(scheme == .dark ? 0.085 : 0.62),
                                          DashboardStyle.blue.opacity(scheme == .dark ? 0.045 : 0.045),
                                          .white.opacity(scheme == .dark ? 0.025 : 0.24)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(RoundedRectangle(cornerRadius: radius).stroke(
                LinearGradient(colors: [.white.opacity(scheme == .dark ? 0.25 : 0.95), .white.opacity(0.045), DashboardStyle.blue.opacity(0.15)],
                               startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.8))
            .shadow(color: .black.opacity(scheme == .dark ? 0.1 : 0.025), radius: 10, x: 0, y: 5)
    }
}

struct GlassActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    var prominent = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(prominent ? Color.white : Color.primary)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background {
                if prominent {
                    RoundedRectangle(cornerRadius: 9).fill(LinearGradient(
                        colors: [Color(red: 0.32, green: 0.63, blue: 1), Color(red: 0.18, green: 0.42, blue: 0.95)],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                } else { GlassCardSurface(radius: 9) }
            }
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(.white.opacity(prominent ? 0.24 : 0), lineWidth: 0.7))
            .shadow(color: DashboardStyle.blue.opacity(prominent && enabled ? 0.2 : 0), radius: 10, y: 3)
            .opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.45)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

struct GlassTabStyle: ButtonStyle {
    @Environment(\.colorScheme) private var scheme
    var selected: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 10, weight: selected ? .semibold : .medium))
            .foregroundStyle(selected ? (scheme == .dark ? DashboardStyle.cyan : Color(red: 0.1, green: 0.35, blue: 0.8)) : Color.secondary)
            .frame(maxWidth: .infinity).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 7).fill(DashboardStyle.blue.opacity(selected ? 0.20 : 0)))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(DashboardStyle.blue.opacity(selected ? 0.32 : 0), lineWidth: 0.7))
            .opacity(configuration.isPressed ? 0.65 : 1)
    }
}

enum DashboardTone {
    case good, warning, danger, neutral
    var color: Color {
        switch self {
        case .good: return .green
        case .warning: return .orange
        case .danger: return .red
        case .neutral: return .secondary
        }
    }
}

extension OverallStatus {
    var title: String {
        switch self {
        case .notConfigured: return "尚未设置监控"
        case .checking: return "正在检测"
        case .healthy: return "出口正常"
        case .disconnected: return "未连接"
        case .partial: return "出口单站确认"
        case .verifying: return "正在重新确认出口"
        case .interrupted: return "检测中断"
        case .wrongExit: return "出口 IP 异常"
        case .exitOnly: return "出口符合设定"
        }
    }
    var subtitle: String {
        switch self {
        case .notConfigured: return "选择检查的连接，并设置预期出口"
        case .checking: return "正在检查所选连接的出口 IP"
        case .healthy: return "检测连接可用 · 出口符合设定"
        case .disconnected: return "加速器尚未连接"
        case .partial: return "仅一个检测源确认了设定出口"
        case .verifying: return "本轮未确认出口，正在持续检测"
        case .interrupted: return "连续两轮未取得有效出口"
        case .wrongExit: return "实测出口与设定 IP 不符"
        case .exitOnly: return "连接状态 —"
        }
    }
    var symbol: String {
        switch self {
        case .notConfigured: return "slider.horizontal.3"
        case .healthy: return "checkmark.circle.fill"
        case .wrongExit: return "exclamationmark.triangle.fill"
        case .interrupted: return "xmark.circle.fill"
        case .disconnected: return "network.slash"
        case .partial: return "circle.lefthalf.filled"
        case .checking, .verifying: return "arrow.triangle.2.circlepath"
        case .exitOnly: return "checkmark.circle"
        }
    }
    var tone: DashboardTone {
        switch self {
        case .healthy: return .good
        case .partial, .verifying, .exitOnly: return .warning
        case .interrupted, .wrongExit: return .danger
        case .notConfigured, .checking, .disconnected: return .neutral
        }
    }
}

extension TimelineState {
    var color: Color {
        switch self {
        case .matching: return DashboardStyle.blue
        case .pending: return .yellow
        case .interrupted: return .orange
        case .wrongExit: return .red
        }
    }
}

struct DashboardRow: Identifiable {
    var id: String
    var label: String
    var value: String
}

struct DashboardData {
    var overall: OverallStatus = .checking
    var isConfigured = true
    var updateTime = ""
    var selectedEntry = "—"
    var actualEntry = "—"
    var entryDetail = ""
    var entryStatus = "—"
    var entryTone: DashboardTone = .neutral
    var measured = "—"
    var expected = ""
    var exitStatus = "正在确认"
    var exitTone: DashboardTone = .neutral
    var probing = false
    var measuring = false
    var speed: String?
    var notifications = false
    var interruptions = "—"
    var interruptedTime = "—"
    var longestInterruption = "—"
    var exitChanges = "—"
    var coverage = "等待采样"
    var eventRows: [DashboardRow] = []
    var timeline: [TimelineSegment] = []
    var windowEnd = Date()
    var windowStart: Date { windowEnd.addingTimeInterval(-StabilityHistory.retention) }

    mutating func apply(entry: EntryState) {
        selectedEntry = entry.selected ?? "—"
        entryDetail = entry.detail ?? ("识别参考 " + (entry.detected ?? "—"))
        actualEntry = "—"
        switch entry.connection {
        case .connected:
            entryStatus = "已连接"; entryTone = .good
            selectedEntry = entry.selected ?? "—"
            actualEntry = entry.detected ?? "—"
        case .disconnected: entryStatus = "未连接"; entryTone = .neutral
        case .unavailable: entryStatus = "—"; entryTone = .neutral
        }
    }
}

final class DashboardModel: ObservableObject {
    @Published var data = DashboardData()
    @Published var eventsVisible = false
    @Published var settingsVisible = false
    func toggleEvents() { eventsVisible.toggle() }
    func closeDetails() { eventsVisible = false }
}

struct DashboardActions {
    let refresh: () -> Void
    let measure: () -> Void
    let notifications: () -> Void
    let quit: () -> Void
    var configure: () -> Void = {}
    var saveConfiguration: (MonitorConfiguration) -> Void = { _ in }
    var cancelConfiguration: () -> Void = {}
}

struct MonitorDashboard: View {
    static let width: CGFloat = 500
    static let preferredHeight: CGFloat = 628
    static let footerHeight: CGFloat = 74
    @ObservedObject var model: DashboardModel
    let actions: DashboardActions
    var height: CGFloat = Self.preferredHeight
    var settingsModel: ConfigurationFormModel? = nil
    private var data: DashboardData { model.data }

    var body: some View {
        Group {
            if model.settingsVisible, let settingsModel {
                ConfigurationView(model: settingsModel, save: actions.saveConfiguration, cancel: actions.cancelConfiguration)
            } else { dashboardContent }
        }
        .frame(width: Self.width, height: height)
        .background(DashboardGlass())
        .clipShape(RoundedRectangle(cornerRadius: 17))
        .overlay(RoundedRectangle(cornerRadius: 17).stroke(
            LinearGradient(colors: [.white.opacity(0.26), .white.opacity(0.04), DashboardStyle.blue.opacity(0.14)],
                           startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.8))
        .tint(DashboardStyle.blue)
    }

    private var dashboardContent: some View {
        VStack(spacing: 0) {
            VStack(spacing: 16) {
                overallStatus
                HStack(alignment: .top, spacing: 12) {
                    exitCard
                    entryCard
                }
            }
            .padding(18)
            Divider()
            VStack(spacing: 12) {
                HStack {
                    Text(model.eventsVisible ? "最近事件" : "最近 30 分钟").font(.system(size: 13, weight: .semibold))
                    Spacer()
                    HStack(spacing: 3) {
                        Button("监控图表") { model.eventsVisible = false }
                            .buttonStyle(GlassTabStyle(selected: !model.eventsVisible))
                        Button(data.eventRows.isEmpty ? "事件记录" : "事件记录 · \(data.eventRows.count)") { model.eventsVisible = true }
                            .buttonStyle(GlassTabStyle(selected: model.eventsVisible))
                    }
                    .padding(3).frame(width: 190)
                    .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.05), lineWidth: 0.7))
                    .accessibilityIdentifier("monitor.content-tabs")
                    #if UI_TESTING
                    .background(DashboardGeometryProbe(name: "tabs"))
                    #endif
                }
                ScrollView {
                    if model.eventsVisible { events }
                    else { monitoring }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                #if UI_TESTING
                .background(DashboardGeometryProbe(name: "content"))
                #endif
            }
            .padding(.horizontal, 18).padding(.vertical, 14)
            .frame(maxHeight: .infinity)
            Divider()
            footer
                .padding(.horizontal, 18)
                .frame(height: Self.footerHeight - 1)
                #if UI_TESTING
                .background(DashboardGeometryProbe(name: "footer"))
                #endif
        }
    }

    private var overallStatus: some View {
        HStack(spacing: 12) {
            Image(systemName: data.overall.symbol)
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(data.overall.tone.color)
                .frame(width: 44, height: 44)
                .background(DashboardStyle.blue.opacity(0.11), in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(.white.opacity(0.12), lineWidth: 0.7))
            VStack(alignment: .leading, spacing: 4) {
                Text(data.overall.title).font(.system(size: 17, weight: .semibold))
                Text(data.overall.subtitle).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button(action: actions.configure) { Image(systemName: "gearshape") }
                .buttonStyle(.plain).foregroundStyle(.secondary).help("监控设置")
                .accessibilityLabel("监控设置")
            VStack(alignment: .trailing, spacing: 4) {
                Circle().fill(data.overall.tone.color).frame(width: 6, height: 6)
                Text(data.probing ? "检测中…" : data.updateTime)
                    .font(.system(size: 10)).foregroundStyle(.secondary).monospacedDigit()
            }
        }
        .frame(height: 48)
        #if UI_TESTING
        .background(DashboardGeometryProbe(name: "summary"))
        #endif
    }

    private var exitCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            cardHeader("出口 IP", "arrow.up.right", data.exitStatus, data.exitTone)
            Text(data.measured).font(.system(size: 21, weight: .semibold)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.5).textSelection(.enabled).help(data.measured)
            Text("设定 \(data.expected)").font(.system(size: 10)).foregroundStyle(.secondary)
                .lineLimit(1).textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, minHeight: 100, maxHeight: 100, alignment: .topLeading)
        .padding(14).background(cardBackground)
        #if UI_TESTING
        .background(DashboardGeometryProbe(name: "exit-card"))
        #endif
    }

    private var entryCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            cardHeader("连接来源", "arrow.down.right", data.entryStatus, data.entryTone)
            Text(data.selectedEntry.components(separatedBy: "|").first ?? data.selectedEntry)
                .font(.system(size: 20, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6)
                .textSelection(.enabled).help(data.selectedEntry)
            Text(data.entryDetail.isEmpty ? "识别参考 \(data.actualEntry)" : data.entryDetail).font(.system(size: 10)).foregroundStyle(.secondary)
                .lineLimit(1).truncationMode(.middle).help(data.entryDetail.isEmpty ? data.actualEntry : data.entryDetail)
        }
        .frame(maxWidth: .infinity, minHeight: 100, maxHeight: 100, alignment: .topLeading)
        .padding(14).background(cardBackground)
        #if UI_TESTING
        .background(DashboardGeometryProbe(name: "entry-card"))
        #endif
    }

    private var cardBackground: some View {
        GlassCardSurface()
    }

    private func cardHeader(_ title: String, _ icon: String, _ status: String, _ tone: DashboardTone) -> some View {
        HStack(spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: icon).foregroundStyle(DashboardStyle.blue)
                Text(title).foregroundStyle(.secondary)
            }
            Spacer(minLength: 2)
            Text(status).foregroundStyle(tone.color).lineLimit(1)
                .padding(.horizontal, 6).padding(.vertical, 3)
                .background(tone.color.opacity(0.09), in: Capsule())
        }.font(.system(size: 10, weight: .medium))
    }

    private var monitoring: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("出口状态时间轴").font(.system(size: 11, weight: .medium))
                Spacer()
                Text(data.coverage).font(.system(size: 10)).foregroundStyle(.secondary)
            }
            VStack(spacing: 4) {
            Chart {
                RectangleMark(xStart: .value("开始", data.windowStart), xEnd: .value("结束", data.windowEnd),
                              yStart: .value("底部", 0), yEnd: .value("顶部", 1))
                    .foregroundStyle(Color.secondary.opacity(0.13))
                ForEach(data.timeline) { segment in
                    RectangleMark(xStart: .value("开始", segment.start), xEnd: .value("结束", segment.end),
                                  yStart: .value("底部", 0), yEnd: .value("顶部", 1))
                        .foregroundStyle(segment.state.color)
                }
            }
            .chartXScale(domain: data.windowStart...data.windowEnd)
            .chartYScale(domain: 0...1).chartYAxis(.hidden).chartLegend(.hidden)
            .chartXAxis(.hidden)
            .frame(height: 40)
            .clipShape(RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(.white.opacity(0.09), lineWidth: 0.7))
            .accessibilityLabel("最近30分钟的出口检测时间轴")
            .accessibilityValue("中断 \(data.interruptions)，出口异常 \(data.exitChanges)")
            #if UI_TESTING
            .background(DashboardGeometryProbe(name: "timeline"))
            #endif
                HStack {
                    Text(data.windowStart, format: .dateTime.hour().minute())
                    Spacer()
                    Text(data.windowStart.addingTimeInterval(900), format: .dateTime.hour().minute())
                    Spacer()
                    Text("现在")
                }.font(.system(size: 9)).foregroundStyle(.secondary).monospacedDigit()
            }
            HStack(spacing: 12) {
                ForEach(TimelineState.allCases, id: \.self) { state in legend(state.rawValue, state.color) }
                legend("未采样", .secondary.opacity(0.35))
            }
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    metric("中断次数", data.interruptions, "wifi.slash", .orange)
                    metric("出口异常", data.exitChanges, "exclamationmark.shield", .red)
                }
                HStack(spacing: 8) {
                    metric("累计中断", data.interruptedTime, "clock", DashboardStyle.blue)
                    metric("最长一次", data.longestInterruption, "timer", DashboardStyle.blue)
                }
            }
        }
        .padding(.bottom, 2)
    }

    private func legend(_ title: String, _ color: Color) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 6, height: 6)
            Text(title).font(.system(size: 9)).foregroundStyle(.secondary)
        }.fixedSize()
    }

    private func metric(_ title: String, _ value: String, _ icon: String, _ color: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 13)).foregroundStyle(color).frame(width: 18)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 10)).foregroundStyle(.secondary)
                Text(value).font(.system(size: 17, weight: .semibold)).monospacedDigit().lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 54, maxHeight: 54)
        .background(GlassCardSurface(radius: 11))
    }

    private var events: some View {
        LazyVStack(alignment: .leading, spacing: 8) {
            if data.eventRows.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.shield").font(.system(size: 24)).foregroundStyle(.secondary)
                    Text("暂无异常记录").font(.system(size: 12)).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity).padding(.vertical, 50)
            } else {
                ForEach(data.eventRows) { row in
                    HStack(alignment: .top, spacing: 12) {
                        Circle().fill(row.value.contains("恢复") ? Color.green : Color.orange)
                            .frame(width: 6, height: 6).padding(.top, 4)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(row.value).font(.system(size: 12)).textSelection(.enabled)
                            Text(row.label).font(.system(size: 10)).foregroundStyle(.secondary).monospacedDigit()
                        }
                        Spacer(minLength: 0)
                    }.padding(12).background(GlassCardSurface(radius: 11))
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var footer: some View {
        VStack(spacing: 5) {
            HStack(spacing: 8) {
                Button("退出监控", action: actions.quit).buttonStyle(.plain).foregroundStyle(.secondary)
                    .keyboardShortcut("q", modifiers: .command)
                    #if UI_TESTING
                    .background(DashboardGeometryProbe(name: "quit"))
                    #endif
                Button(action: actions.notifications) {
                    Image(systemName: data.notifications ? "bell.badge.fill" : "bell")
                }
                .buttonStyle(.plain).foregroundStyle(.secondary).disabled(data.notifications)
                .help(data.notifications ? "系统通知已开启" : "开启系统通知")
                .accessibilityLabel(data.notifications ? "通知已开启" : "开启通知")
                #if UI_TESTING
                .background(DashboardGeometryProbe(name: "notifications"))
                #endif
                Spacer(minLength: 8)
                Button(data.measuring ? "测速中…" : "下载测速", action: actions.measure)
                    .disabled(!data.isConfigured || data.measuring).keyboardShortcut("s", modifiers: .command)
                    .buttonStyle(GlassActionStyle())
                    #if UI_TESTING
                    .background(DashboardGeometryProbe(name: "speed"))
                    #endif
                Button(!data.isConfigured ? "开始设置" : (data.probing ? "检测中…" : "立即检测"), action: data.isConfigured ? actions.refresh : actions.configure)
                    .disabled(data.isConfigured && data.probing).keyboardShortcut("r", modifiers: .command)
                    .buttonStyle(GlassActionStyle(prominent: true))
                    #if UI_TESTING
                    .background(DashboardGeometryProbe(name: "refresh"))
                    #endif
            }.controlSize(.regular)
            Text(data.speed ?? " ").font(.system(size: 10)).foregroundStyle(.secondary)
                .lineLimit(1).frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
}

#if UI_TESTING
enum DashboardGeometry { static var views: [String: NSView] = [:] }
struct DashboardGeometryProbe: NSViewRepresentable {
    let name: String
    func makeNSView(context: Context) -> NSView {
        let view = NSView(); DashboardGeometry.views[name] = view; return view
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
#endif
