import Foundation

/// What the iPhone still has to tell the hub about where it is (docs/hub-api.md §15), kept on
/// the device: a report that fails (the Wi-Fi dropping as the user leaves home, the hub
/// restarting) is sent again at the next chance instead of being lost.
///
/// It also keeps, per zone, whether the iPhone was last inside it, so a crossing is derived
/// from iOS's region states rather than its enter and exit callbacks alone, and the newest
/// position the hub took, so the cached, older fix iOS hands out when monitoring starts is
/// never sent again.
public struct LocationOutbox: Codable, Hashable, Sendable {
    /// The newest position not sent yet; a newer one replaces it.
    public private(set) var fix: LocationFix?
    /// The zone crossings not sent yet, oldest first.
    public private(set) var transitions: [ZoneTransitionIn] = []
    /// When the newest position the hub took was recorded.
    public private(set) var sentFixAt: Date?
    /// Inside (`true`) or outside each zone, as last seen.
    public private(set) var inside: [String: Bool] = [:]

    /// iOS monitors 20 regions at most; a few crossings each is plenty to catch up.
    public static let maxTransitions = 40

    public init() {}

    public var isEmpty: Bool { fix == nil && transitions.isEmpty }
    public var pendingCount: Int { transitions.count + (fix == nil ? 0 : 1) }

    /// Queues a position, unless one recorded at the same time or later is already queued or sent.
    @discardableResult
    public mutating func add(_ new: LocationFix) -> Bool {
        if let newest = [fix?.recordedAt, sentFixAt].compactMap { $0 }.max(), new.recordedAt <= newest {
            return false
        }
        fix = new
        return true
    }

    /// A zone's state as iOS determined it. Back: the crossing queued, or nil when the state did
    /// not change or is the first one seen for the zone (nothing crossed: the app just started
    /// watching it).
    @discardableResult
    public mutating func zone(_ id: String, inside now: Bool, at: Date, position: LocationFix?) -> ZoneTransitionIn? {
        let before = inside[id]
        inside[id] = now
        guard let before, before != now else { return nil }
        let crossing = ZoneTransitionIn(zone: id, kind: now ? .enter : .exit, at: at, position: position)
        transitions.append(crossing)
        if transitions.count > Self.maxTransitions { transitions.removeFirst(transitions.count - Self.maxTransitions) }
        return crossing
    }

    /// Forgets the zones the hub no longer names, and their unsent crossings (the hub would
    /// refuse them).
    public mutating func keepZones(_ ids: Set<String>) {
        inside = inside.filter { ids.contains($0.key) }
        transitions.removeAll { !ids.contains($0.zone) }
    }

    public enum Report: Hashable, Sendable {
        case transition(ZoneTransitionIn)
        case fix(LocationFix)
    }

    /// The next report to send: the crossings in order, then the position.
    public var next: Report? {
        if let first = transitions.first { return .transition(first) }
        return fix.map(Report.fix)
    }

    /// How sending a report ended.
    public enum Outcome: Hashable, Sendable {
        /// The hub has it.
        case sent
        /// The hub refused it for good (a `422`): sending it again would not help.
        case refused
        /// No answer, or a passing error: it stays queued.
        case failed
    }

    /// Records how a report from `next` ended: sent or refused, it leaves the queue.
    public mutating func settle(_ report: Report, _ outcome: Outcome) {
        guard outcome != .failed else { return }
        switch report {
        case .transition(let crossing):
            if let index = transitions.firstIndex(of: crossing) { transitions.remove(at: index) }
            if outcome == .sent, let position = crossing.position { markSent(position) }
        case .fix(let sent):
            if fix == sent { fix = nil }
            if outcome == .sent { markSent(sent) }
        }
    }

    private mutating func markSent(_ position: LocationFix) {
        let newest = max(sentFixAt ?? .distantPast, position.recordedAt)
        sentFixAt = newest
        if let fix, fix.recordedAt <= newest { self.fix = nil }
    }
}
