import Foundation

struct Probe: Codable {
    let name: String
    let ip: String?
    let error: String?
}

struct Snapshot: Codable {
    let probes: [Probe]
    let entry: EntryState
    let date: Date
}

enum ExitStatus: String, Codable {
    case checking, matched, partial, mismatch, pending, unavailable
}

struct MonitorEvent: Codable {
    let date: Date
    let text: String
}

struct MonitorState {
    var status: ExitStatus = .checking
    var observedIPs: [String] = []
    private var failures = 0
    private var lastExitAlert: String?
    private var exitIncident = false

    mutating func accept(_ snapshot: Snapshot, expected: String) -> [(String, Bool)] {
        var events: [(String, Bool)] = []
        observedIPs = Array(Set(snapshot.probes.compactMap(\.ip))).sorted()
        let unexpected = observedIPs.filter { $0 != expected }
        if !unexpected.isEmpty {
            status = .mismatch
            exitIncident = true
            failures = 0
            let key = unexpected.joined(separator: "、")
            if lastExitAlert != key {
                events.append(("出口异常：实测 \(key)，设定 \(expected)", true))
                lastExitAlert = key
            }
        } else if observedIPs.isEmpty {
            failures += 1
            status = failures >= 2 ? .unavailable : .pending
            if failures == 2 {
                exitIncident = true
                events.append(("检测中断：连续两轮未确认出口", true))
                // A subsequent mismatch must alert again after an interruption.
                lastExitAlert = nil
            }
        } else {
            status = snapshot.probes.filter { $0.ip == expected }.count >= 2 ? .matched : .partial
            failures = 0
            lastExitAlert = nil
            if exitIncident {
                events.append(("出口已恢复：\(expected)", false))
                exitIncident = false
            }
        }
        return events
    }

    mutating func invalidate() {
        status = .checking
        observedIPs = []
        failures = 0
    }
}

struct SampleRound: Codable {
    let startedAt: Date
    let completedAt: Date
    let session: String
    let unknown: Bool
    let wrongExit: Bool
}

struct StabilitySummary: Codable {
    var samples = 0
    var interruptions = 0
    var interruptedSeconds: TimeInterval = 0
    var longestSeconds: TimeInterval = 0
    var exitChanges = 0
    var observedSeconds: TimeInterval = 0
}

struct StabilityHistory: Codable {
    static let key = "exitMonitorHistoryV1"
    static let retention: TimeInterval = 1800
    static let maximumGap: TimeInterval = 45
    private(set) var rounds: [SampleRound] = []

    static func load(monitorID: String, at now: Date = Date(), defaults: UserDefaults = .standard) -> Self {
        guard let data = defaults.data(forKey: key + "." + monitorID),
              var result = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        result.prune(at: now)
        return result
    }
    func save(monitorID: String, defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key + "." + monitorID) }
    }
    mutating func prune(at now: Date) {
        // Retain boundary context so one continuing incident isn't counted anew.
        let cutoff = now.addingTimeInterval(-Self.retention)
        rounds.removeAll { $0.completedAt > now }
        let first = rounds.firstIndex { $0.completedAt >= cutoff } ?? rounds.count
        if first > 2 { rounds.removeFirst(first - 2) }
    }
    mutating func append(_ snapshot: Snapshot, startedAt: Date, session: String, expected: String) {
        append(SampleRound(startedAt: startedAt, completedAt: snapshot.date, session: session,
                           unknown: snapshot.probes.allSatisfy { $0.ip == nil },
                           wrongExit: snapshot.probes.contains { $0.ip != nil && $0.ip != expected }))
    }
    mutating func append(_ round: SampleRound) {
        rounds.append(round)
        prune(at: round.completedAt)
    }

    func summary(at now: Date = Date(), activeSession: String? = nil) -> StabilitySummary {
        let cutoff = now.addingTimeInterval(-Self.retention)
        let valid = rounds.filter { $0.completedAt <= now }
        var result = StabilitySummary()
        var previous: SampleRound?
        var firstMissing: Date?
        var missingCount = 0
        var outage: Date?
        var wrongStart: Date?

        func closeOutage(_ end: Date) {
            guard let start = outage, end >= cutoff else { return }
            let duration = max(0, end.timeIntervalSince(max(start, cutoff)))
            result.interruptions += 1
            result.interruptedSeconds += duration
            result.longestSeconds = max(result.longestSeconds, duration)
        }
        func closeWrong(_ end: Date) {
            if let start = wrongStart, end >= cutoff, start <= now { result.exitChanges += 1 }
        }

        for round in valid {
            let contiguous = previous.map {
                $0.session == round.session && round.startedAt >= $0.completedAt
                    && round.startedAt.timeIntervalSince($0.completedAt) <= Self.maximumGap
            } ?? false
            if !contiguous {
                if let previous { closeOutage(previous.completedAt); closeWrong(previous.completedAt) }
                firstMissing = nil; missingCount = 0; outage = nil; wrongStart = nil
            }
            if round.completedAt >= cutoff {
                result.samples += 1
                let start = contiguous ? previous!.completedAt : round.startedAt
                result.observedSeconds += max(0, round.completedAt.timeIntervalSince(max(start, cutoff)))
            }
            if round.unknown {
                if firstMissing == nil { firstMissing = round.startedAt }
                missingCount += 1
                if missingCount >= 2 && outage == nil { outage = firstMissing }
            } else {
                closeOutage(round.completedAt)
                firstMissing = nil; missingCount = 0; outage = nil
            }
            if round.wrongExit {
                if wrongStart == nil { wrongStart = round.startedAt }
            } else if !round.unknown {
                closeWrong(round.completedAt)
                wrongStart = nil
            }
            previous = round
        }
        if let previous {
            // Never extend an outage through app exits, sleep, or missing sampling.
            let live = previous.session == activeSession
                && now.timeIntervalSince(previous.completedAt) <= Self.maximumGap
            let end = live ? now : previous.completedAt
            closeOutage(end)
            closeWrong(end)
        }
        return result
    }
}

// The overall status uses connection availability and measured exit status.
// Best-effort entry recognition never downgrades a healthy connection.
enum OverallStatus: CaseIterable {
    case notConfigured, checking, healthy, disconnected, partial, verifying, interrupted, wrongExit, exitOnly

    static func resolve(exit: ExitStatus, entry: EntryConnection?) -> Self {
        if exit == .mismatch { return .wrongExit }
        if entry == .disconnected { return .disconnected }
        switch exit {
        case .checking: return .checking
        case .matched: return entry == .connected ? .healthy : .exitOnly
        case .partial: return .partial
        case .pending: return .verifying
        case .unavailable: return .interrupted
        case .mismatch: return .wrongExit
        }
    }
}

enum TimelineState: String, CaseIterable {
    case matching = "出口匹配"
    case pending = "未确认"
    case interrupted = "中断"
    case wrongExit = "出口异常"
}

struct TimelineSegment: Identifiable {
    let id: Int
    let start: Date
    let end: Date
    let state: TimelineState
}

extension StabilityHistory {
    func timeline(at now: Date = Date(), activeSession: String? = nil) -> [TimelineSegment] {
        let cutoff = now.addingTimeInterval(-Self.retention)
        let valid = rounds.filter { $0.completedAt <= now }
        func contiguous(_ a: SampleRound, _ b: SampleRound) -> Bool {
            a.session == b.session && b.startedAt >= a.completedAt
                && b.startedAt.timeIntervalSince(a.completedAt) <= Self.maximumGap
        }
        return valid.enumerated().compactMap { index, round in
            let next = index + 1 < valid.count ? valid[index + 1] : nil
            let previous = index > 0 ? valid[index - 1] : nil
            var end = round.completedAt
            if let next, contiguous(round, next) { end = next.startedAt }
            else if next == nil, round.session == activeSession,
                    now.timeIntervalSince(round.completedAt) <= Self.maximumGap { end = now }
            let start = max(cutoff, round.startedAt)
            end = min(end, now)
            guard end > start else { return nil }
            let state: TimelineState
            if round.wrongExit { state = .wrongExit }
            else if round.unknown {
                let preceded = previous.map { $0.unknown && contiguous($0, round) } ?? false
                let followed = next.map { $0.unknown && contiguous(round, $0) } ?? false
                state = preceded || followed ? .interrupted : .pending
            } else { state = .matching }
            return TimelineSegment(id: index, start: start, end: end, state: state)
        }
    }
}
