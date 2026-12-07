import Darwin
import Foundation

struct CommandResult { let code: Int32; let output: String }
func run(_ executable: String, _ arguments: [String], timeout: TimeInterval = 25) -> CommandResult {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    do {
        try process.run()
        let stop = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: stop)
        defer { stop.cancel() }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return CommandResult(code: process.terminationStatus, output: String(decoding: data, as: UTF8.self))
    } catch { return CommandResult(code: -1, output: "") }
}
func isIPv4(_ string: String) -> Bool { IPv4Address.normalized(string) != nil }
func curl(_ url: String, configuration: MonitorConfiguration, deadline: Int = 6, extra: [String] = []) -> CommandResult {
    run("/usr/bin/curl", ["-q", "--silent", "--show-error", "-4", "--connect-timeout", "4",
                         "--max-time", String(deadline), "--max-filesize", "1100000"]
        + configuration.curlRouteArguments() + extra + [url], timeout: TimeInterval(deadline + 2))
}
func probe(_ name: String, _ url: String, configuration: MonitorConfiguration) -> Probe {
    let result = curl(url, configuration: configuration, extra: ["--fail"])
    var answer: String?
    if result.code == 0 {
        if name == "Cloudflare" {
            answer = result.output.split(separator: "\n").first { $0.hasPrefix("ip=") }.map { String($0.dropFirst(3)) }
        } else if let data = result.output.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: String] { answer = json["ip"] }
    }
    let ip = answer.flatMap { isIPv4($0) ? $0 : nil }
    return Probe(name: name, ip: ip, error: ip == nil ? (result.code == 28 ? "超时" : "未取得有效出口") : nil)
}
private final class ProbeSlots {
    private let lock = NSLock()
    private var values: [Int: Probe] = [:]
    func store(_ value: Probe, at index: Int) { lock.lock(); values[index] = value; lock.unlock() }
    func take() -> [Probe] { lock.lock(); defer { lock.unlock() }; return values.keys.sorted().compactMap { values[$0] } }
}
func sample(configuration: MonitorConfiguration, executor: DispatchQueue) -> Snapshot {
    let targets = [("Cloudflare", "https://www.cloudflare.com/cdn-cgi/trace"),
                   ("ipify", "https://api.ipify.org?format=json")]
    let group = DispatchGroup()
    let slots = ProbeSlots()
    for (index, target) in targets.enumerated() {
        group.enter()
        executor.async {
            slots.store(probe(target.0, target.1, configuration: configuration), at: index)
            group.leave()
        }
    }
    var client: EntryState?
    if configuration.clientIntegration == .xigua { client = AcceleratorReader.read() }
    group.wait()
    let probes = slots.take()
    let available = probes.contains { $0.ip != nil }
    var entry = EntryState(selected: configuration.name, connection: available ? .connected : .unavailable)
    entry.detail = configuration.routeDescription
    if let client {
        entry.connection = client.connection
        if client.connection == .connected { entry.selected = client.selected ?? configuration.name }
        entry.detected = client.detected
        entry.detail = "西瓜加速 · 识别参考 " + (client.detected ?? "—")
    }
    return Snapshot(probes: probes, entry: entry, date: Date())
}
func downloadSpeed(configuration: MonitorConfiguration) -> String {
    let result = curl("https://speed.cloudflare.com/__down?bytes=1000000", configuration: configuration, deadline: 20,
                      extra: ["--fail", "--output", "/dev/null", "--write-out", "%{http_code} %{speed_download} %{size_download}"])
    let values = result.output.split(whereSeparator: { $0.isWhitespace }).compactMap { Double($0) }
    guard [0, 28].contains(result.code), values.count == 3, values[0] == 200, values[2] >= 16384 else { return "测速失败：连接超时或样本不足" }
    return String(format: "下载 %.2f Mbps", values[1] * 8 / 1_000_000) + (result.code == 28 ? " · 限时采样" : "")
}
