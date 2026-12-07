import CryptoKit
import Darwin
import Foundation

enum ConnectionRoute: String, Codable, CaseIterable, Identifiable {
    case httpProxy, socks5Proxy, systemRoute
    var id: String { rawValue }
    var title: String {
        switch self {
        case .httpProxy: return "HTTP 代理"
        case .socks5Proxy: return "SOCKS5 代理"
        case .systemRoute: return "当前网络路由"
        }
    }
    var scheme: String { self == .socks5Proxy ? "socks5h" : "http" }
}

enum ClientIntegration: String, Codable, CaseIterable, Identifiable {
    case none, xigua
    var id: String { rawValue }
    var title: String { self == .none ? "不读取客户端信息" : "西瓜加速（可选）" }
}

enum ConfigurationError: LocalizedError {
    case invalid(String)
    var errorDescription: String? {
        switch self { case .invalid(let message): return message }
    }
}

enum IPv4Address {
    static func normalized(_ text: String) -> String? {
        guard !text.utf8.contains(0) else { return nil }
        var address = in_addr()
        guard text.withCString({ inet_pton(AF_INET, $0, &address) }) == 1 else { return nil }
        var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        guard inet_ntop(AF_INET, &address, &buffer, socklen_t(buffer.count)) != nil else { return nil }
        return String(cString: buffer)
    }
}

struct MonitorConfiguration: Codable, Equatable {
    var schemaVersion = 1
    var name = "我的连接"
    var route: ConnectionRoute = .httpProxy
    var proxyAddress = ""
    var expectedIP = ""
    var clientIntegration: ClientIntegration = .none

    init(name: String = "我的连接", route: ConnectionRoute = .httpProxy,
         proxyAddress: String = "", expectedIP: String = "", clientIntegration: ClientIntegration = .none) {
        self.name = name; self.route = route; self.proxyAddress = proxyAddress
        self.expectedIP = expectedIP; self.clientIntegration = clientIntegration
    }

    private enum CodingKeys: String, CodingKey { case schemaVersion, name, route, proxyAddress, expectedIP, clientIntegration }
    init(from decoder: Decoder) throws {
        let data = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try data.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        guard schemaVersion == 1 else { throw ConfigurationError.invalid("不支持此配置版本") }
        name = try data.decodeIfPresent(String.self, forKey: .name) ?? "我的连接"
        route = try data.decode(ConnectionRoute.self, forKey: .route)
        proxyAddress = try data.decodeIfPresent(String.self, forKey: .proxyAddress) ?? ""
        expectedIP = try data.decodeIfPresent(String.self, forKey: .expectedIP) ?? ""
        clientIntegration = try data.decodeIfPresent(ClientIntegration.self, forKey: .clientIntegration) ?? .none
    }

    func validated(requireExpectedIP: Bool = true) throws -> Self {
        guard schemaVersion == 1 else { throw ConfigurationError.invalid("不支持此配置版本") }
        var result = self
        result.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.name.isEmpty, result.name.count <= 48 else {
            throw ConfigurationError.invalid("连接名称需要填写，最多 48 个字符")
        }
        if route == .systemRoute { result.proxyAddress = "" }
        else {
            let input = proxyAddress.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !input.isEmpty, !input.contains(where: { $0.isWhitespace || $0.isNewline }),
                  input.rangeOfCharacter(from: .controlCharacters) == nil else {
                throw ConfigurationError.invalid("请填写代理地址，例如 127.0.0.1:7890")
            }
            let text = input.contains("://") ? input : route.scheme + "://" + input
            guard var url = URLComponents(string: text), let host = url.host, !host.isEmpty,
                  let port = url.port, (1...65535).contains(port),
                  url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
                  url.path.isEmpty || url.path == "/" else {
                throw ConfigurationError.invalid("代理地址应为主机:端口，当前版本不支持账号密码、路径或查询参数")
            }
            let schemes = route == .httpProxy ? ["http"] : ["socks5", "socks5h"]
            guard let scheme = url.scheme?.lowercased(), schemes.contains(scheme) else {
                throw ConfigurationError.invalid("地址协议与所选连接方式不一致")
            }
            url.scheme = route.scheme
            url.host = host.lowercased()
            url.path = ""
            guard let normalized = url.string else { throw ConfigurationError.invalid("无法识别代理地址") }
            result.proxyAddress = normalized
        }
        let target = expectedIP.trimmingCharacters(in: .whitespacesAndNewlines)
        if requireExpectedIP {
            guard let normalized = IPv4Address.normalized(target) else {
                throw ConfigurationError.invalid("请填写有效的预期出口 IPv4 地址")
            }
            result.expectedIP = normalized
        } else { result.expectedIP = IPv4Address.normalized(target) ?? "" }
        return result
    }

    var routeDescription: String {
        route == .systemRoute ? "当前系统路由 · 不指定代理" : route.title + " · " + proxyAddress
    }
    var monitorID: String {
        let normalized = (try? validated()) ?? self
        let value = normalized.route.rawValue + "\n" + normalized.proxyAddress + "\n" + normalized.expectedIP
        return SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }
    var routeIdentity: String { route.rawValue + "\n" + proxyAddress }

    func curlRouteArguments() -> [String] {
        // Explicitly override proxy environment variables in both modes.
        route == .systemRoute ? ["--proxy", "", "--noproxy", "*"] : ["--proxy", proxyAddress, "--noproxy", ""]
    }
}

struct ConfigurationStore {
    let url: URL
    init(url: URL? = nil) {
        self.url = url ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/ExitMonitor/configuration.json")
    }
    func load() throws -> MonitorConfiguration? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(MonitorConfiguration.self, from: Data(contentsOf: url)).validated()
    }
    func save(_ configuration: MonitorConfiguration) throws {
        let valid = try configuration.validated()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let parent = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true,
                                               attributes: [.posixPermissions: 0o700])
        try encoder.encode(valid).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
    static func read(_ path: String) throws -> MonitorConfiguration {
        try JSONDecoder().decode(MonitorConfiguration.self, from: Data(contentsOf: URL(fileURLWithPath: path))).validated()
    }
}
