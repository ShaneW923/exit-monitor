import SwiftUI

final class ConfigurationFormModel: ObservableObject {
    @Published var draft = MonitorConfiguration()
    @Published var isFirstRun = true
    @Published var isChecking = false
    @Published var candidateIP: String?
    @Published var probeMessage = ""
    @Published var error: String?
    private var probeGeneration = 0
    private var probedRoute: String?

    func begin(configuration: MonitorConfiguration?) {
        draft = configuration ?? MonitorConfiguration()
        isFirstRun = configuration == nil
        invalidateProbe()
        error = nil
    }
    var canProbe: Bool {
        var value = draft
        value.expectedIP = ""
        if value.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { value.name = "我的连接" }
        return (try? value.validated(requireExpectedIP: false)) != nil
    }
    var validationMessage: String? {
        do { _ = try draft.validated(); return nil }
        catch { return error.localizedDescription }
    }
    var canSave: Bool { validationMessage == nil && !isChecking }
    var canUseCandidate: Bool { candidateIP != nil && probedRoute == draft.routeIdentity }

    func invalidateProbe() {
        probeGeneration += 1
        candidateIP = nil
        probedRoute = nil
        probeMessage = ""
        isChecking = false
    }
    func probeCurrentExit() {
        var value = draft
        value.expectedIP = ""
        value.clientIntegration = .none
        if value.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { value.name = "我的连接" }
        let configuration: MonitorConfiguration
        do { configuration = try value.validated(requireExpectedIP: false) }
        catch { self.error = error.localizedDescription; return }
        invalidateProbe()
        error = nil
        isChecking = true
        let generation = probeGeneration
        let identity = draft.routeIdentity
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = sample(configuration: configuration, executor: .global(qos: .utility))
            DispatchQueue.main.async {
                self?.acceptProbe(result, generation: generation, routeIdentity: identity)
            }
        }
    }
    // An explicit user action is required before a detected IP becomes expected.
    func useCandidate() {
        guard canUseCandidate, let candidateIP else { return }
        draft.expectedIP = candidateIP
        error = nil
    }
    func acceptProbe(_ snapshot: Snapshot, generation: Int, routeIdentity: String) {
        guard generation == probeGeneration, routeIdentity == draft.routeIdentity else { return }
        isChecking = false
        let ips = Set(snapshot.probes.compactMap(\.ip))
        probedRoute = routeIdentity
        candidateIP = ips.count == 1 ? ips.first : nil
        if ips.isEmpty {
            probeMessage = "未取得有效出口，请检查连接；也可手动填写已知 IP。"
        } else if ips.count > 1 {
            probeMessage = "检测源返回了不同 IP，请核对网络后重试。"
        } else {
            probeMessage = snapshot.probes.compactMap(\.ip).count > 1 ? "两个检测源结果一致" : "仅一个检测源确认了此 IP"
        }
    }
}

struct ConfigurationView: View {
    @ObservedObject var model: ConfigurationFormModel
    let save: (MonitorConfiguration) -> Void
    let cancel: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "slider.horizontal.3").font(.system(size: 23))
                    .foregroundStyle(DashboardStyle.blue).frame(width: 42, height: 42)
                    .background(DashboardStyle.blue.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.isFirstRun ? "设置出口监控" : "监控设置").font(.system(size: 17, weight: .semibold))
                    Text("选择检查的连接，并设置预期出口").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
            }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 11) {
                    section("1", "选择要检查的连接")
                    HStack(alignment: .top, spacing: 14) {
                        field("连接名称", placeholder: "例如：工作代理", text: $model.draft.name)
                        VStack(alignment: .leading, spacing: 6) {
                            Text("连接方式").font(.system(size: 11)).foregroundStyle(.secondary)
                            Picker("连接方式", selection: $model.draft.route) {
                                ForEach(ConnectionRoute.allCases) { Text($0.title).tag($0) }
                            }
                            .labelsHidden().font(.system(size: 12)).frame(height: 34)
                        }.frame(width: 190)
                    }
                    if model.draft.route != .systemRoute {
                        field("代理地址", placeholder: "127.0.0.1:7890", text: $model.draft.proxyAddress)
                    } else {
                        Text("不指定 HTTP/SOCKS 代理，检测请求跟随当前网络路由，仍可能经过 VPN 或 TUN。")
                            .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    section("2", "检测当前出口")
                    HStack {
                        Button(model.isChecking ? "检测中…" : "检测当前出口", action: model.probeCurrentExit)
                            .buttonStyle(GlassActionStyle()).disabled(!model.canProbe || model.isChecking)
                        if model.isChecking { ProgressView().controlSize(.small) }
                        Spacer()
                    }
                    if let ip = model.candidateIP {
                        HStack {
                            Text(ip).font(.system(size: 18, weight: .semibold)).monospacedDigit().textSelection(.enabled)
                            Spacer()
                            Button("使用这个 IP", action: model.useCandidate)
                                .buttonStyle(GlassActionStyle()).disabled(!model.canUseCandidate)
                        }
                    }
                    if !model.probeMessage.isEmpty {
                        Text(model.probeMessage).font(.system(size: 11)).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    section("3", "设置预期出口")
                    field("预期出口 IPv4", placeholder: "填写你确认正确的出口 IP", text: $model.draft.expectedIP)
                    DisclosureGroup("可选客户端信息") {
                        VStack(alignment: .leading, spacing: 8) {
                            Picker("读取来源", selection: $model.draft.clientIntegration) {
                                ForEach(ClientIntegration.allCases) { Text($0.title).tag($0) }
                            }
                            Text("仅补充客户端当前选中的节点。关闭后仍可监控出口。")
                                .font(.system(size: 11)).foregroundStyle(.secondary)
                        }.padding(.top, 8)
                    }.font(.system(size: 12))
                }.padding(.vertical, 2).padding(.trailing, 2)
            }
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                Text(model.error ?? model.validationMessage ?? "保存后，将按这份配置持续检查出口。")
                    .font(.system(size: 10)).foregroundStyle(model.error == nil ? Color.secondary : Color.red)
                    .fixedSize(horizontal: false, vertical: true).frame(minHeight: 14, alignment: .leading)
                HStack {
                    Button(model.isFirstRun ? "稍后设置" : "取消", action: cancel)
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                    Spacer()
                    Button(model.isFirstRun ? "保存并开始监控" : "保存配置") { save(model.draft) }
                        .buttonStyle(GlassActionStyle(prominent: true)).disabled(!model.canSave)
                }
            }
        }
        .padding(18)
        .onChange(of: model.draft.routeIdentity) { _ in model.invalidateProbe(); model.error = nil }
    }
    private func section(_ number: String, _ title: String) -> some View {
        HStack(spacing: 7) {
            Text(number).font(.system(size: 10, weight: .semibold)).foregroundStyle(DashboardStyle.blue)
                .frame(width: 18, height: 18).background(DashboardStyle.blue.opacity(0.12), in: Circle())
            Text(title).font(.system(size: 12, weight: .semibold))
        }
    }
    private func field(_ title: String, placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 11)).foregroundStyle(.secondary)
            TextField(placeholder, text: text).textFieldStyle(.plain).font(.system(size: 12))
                .padding(9).background(GlassCardSurface(radius: 9))
        }
    }
}
