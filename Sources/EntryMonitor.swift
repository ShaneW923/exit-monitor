import Foundation
import SQLite3

struct EntrySelection: Equatable {
    let profile: Int64
    let group: String
    let node: String
}

enum EntryConnection: String, Codable {
    case connected, disconnected, unavailable
}

struct EntryState: Codable {
    var selected: String?
    var detail: String?
    var detected: String?
    var connection: EntryConnection = .unavailable
}

// Only read the active profile ID and selected map. Never read account tokens,
// subscriptions, or encrypted node credentials, and never mutate accelerator data.
enum AcceleratorReader {
    static var preferencesURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Preferences/uk.sk.client.plist")
    }
    static var databaseURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/uk.sk.client/database.sqlite")
    }

    static func configuration() -> [String: Any]? {
        guard let data = try? Data(contentsOf: preferencesURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let text = plist["flutter.config"] as? String,
              let json = text.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: json)) as? [String: Any]
    }

    static func selection() -> EntrySelection? {
        guard let config = configuration(), let id = config["currentProfileId"] as? NSNumber else { return nil }
        var database: OpaquePointer?
        guard sqlite3_open_v2(databaseURL.path, &database, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK else {
            if let database { sqlite3_close(database) }
            return nil
        }
        defer { sqlite3_close(database) }
        sqlite3_busy_timeout(database, 150)
        var query: OpaquePointer?
        guard sqlite3_prepare_v2(database, "SELECT current_group_name,selected_map FROM profiles WHERE id=?", -1, &query, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(query) }
        sqlite3_bind_int64(query, 1, id.int64Value)
        guard sqlite3_step(query) == SQLITE_ROW,
              let groupText = sqlite3_column_text(query, 0),
              let mapText = sqlite3_column_text(query, 1) else { return nil }
        let group = String(cString: groupText)
        guard let data = String(cString: mapText).data(using: .utf8),
              let map = try? JSONDecoder().decode([String: String].self, from: data),
              let node = map[group], !node.isEmpty else { return nil }
        return EntrySelection(profile: id.int64Value, group: group, node: node)
    }

    static func read() -> EntryState {
        let selected = selection()?.node
        let processes = run("/bin/ps", ["-axwo", "pid=,comm="], timeout: 2)
        guard processes.code == 0 else { return EntryState(selected: selected) }
        let ids = processes.output.split(separator: "\n").compactMap { line -> String? in
            let fields = line.split(maxSplits: 1, whereSeparator: { $0.isWhitespace })
            guard fields.count == 2, fields[1].hasSuffix("/Contents/MacOS/FlClashCore") else { return nil }
            return String(fields[0])
        }
        guard !ids.isEmpty else { return EntryState(selected: selected, connection: .disconnected) }
        let patch = configuration()?["patchClashConfig"] as? [String: Any] ?? [:]
        var ports = Set<Int>()
        for key in ["mixed-port", "port", "socks-port"] {
            if let value = patch[key] as? Int, value > 0 { ports.insert(value) }
        }
        let names: [String: String] = [:]
        var observations: [CoreObservation] = []
        for id in ids {
            let report = run("/usr/bin/nettop", ["-L", "1", "-n", "-p", id, "-J", "state"], timeout: 2)
            guard report.code == 0, report.output.contains("FlClashCore.") else { continue }
            observations.append(CoreObservation.parse(report.output, ports: ports, names: names))
        }
        guard !observations.isEmpty else { return EntryState(selected: selected) }
        let connected = observations.contains { $0.connected }
        let detected = Set(observations.compactMap(\.detected))
        return EntryState(selected: selected, detected: connected && detected.count == 1 ? detected.first : nil,
                          connection: connected ? .connected : .disconnected)
    }
}

struct CoreObservation {
    let connected: Bool
    let detected: String?

    static func parse(_ report: String, ports: Set<Int>, names: [String: String]) -> Self {
        var connected = false
        var recognized: [String: Set<String>] = [:]
        var unnamed = Set<String>()
        func endpoint(_ text: String) -> (String, Int)? {
            guard let split = text.lastIndex(of: ":"), let port = Int(text[text.index(after: split)...]) else { return nil }
            return (String(text[..<split]), port)
        }
        func publicIPv4(_ text: String) -> Bool {
            guard isIPv4(text) else { return false }
            let a = text.split(separator: ".").compactMap { Int($0) }
            return ![0, 10, 127].contains(a[0]) && a[0] < 224
                && !(a[0] == 169 && a[1] == 254) && !(a[0] == 192 && a[1] == 168)
                && !(a[0] == 172 && (16...31).contains(a[1]))
                && !(a[0] == 100 && (64...127).contains(a[1]))
                && !(a[0] == 198 && (18...19).contains(a[1]))
        }
        for line in report.split(separator: "\n") {
            let columns = line.split(separator: ",", omittingEmptySubsequences: false)
            guard columns.count >= 2, columns[0].hasPrefix("tcp"),
                  let space = columns[0].firstIndex(of: " ") else { continue }
            let pair = columns[0][columns[0].index(after: space)...].components(separatedBy: "<->")
            guard pair.count == 2, let local = endpoint(pair[0]) else { continue }
            let state = columns[1].lowercased()
            if state == "listen" || state == "listening" {
                let loopbackOrWildcard = ["127.0.0.1", "::1", "*", "0.0.0.0", "::"].contains(local.0)
                let octets = local.0.split(separator: ".").compactMap { Int($0) }
                let tun = octets.count == 4 && octets[0] == 198 && (18...19).contains(octets[1])
                if (loopbackOrWildcard && ports.contains(local.1)) || tun { connected = true }
            }
            guard state == "established", let remote = endpoint(pair[1]), publicIPv4(remote.0),
                  ![53, 80, 443, 853].contains(remote.1) else { continue }
            if let name = names[String(remote.1)] { recognized[name, default: []].insert(pair[1]) }
            else { unnamed.insert(pair[1]) }
        }
        // Recognition is reference only. Multiple possible nodes are left blank,
        // rather than choosing the first old connection or affecting health/alerts.
        var detected: String?
        if recognized.count == 1, let item = recognized.first {
            detected = item.key + (item.value.count == 1 ? " · " + item.value.first! : "")
        } else if recognized.isEmpty && unnamed.count == 1 { detected = unnamed.first }
        return Self(connected: connected, detected: connected ? detected : nil)
    }
}
