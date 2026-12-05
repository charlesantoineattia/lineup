import Foundation

/// A kitchen timer: a recipe step's or a free one, several at once (DESIGN §7.8).
public struct KitchenTimer: Hashable, Sendable, Codable, Identifiable {
    /// `<guideId>:<stepIndex>` for a step's timer, `free:<uuid>` for a free one.
    public let key: String
    public var label: String
    /// The guide's title, or empty for a free timer.
    public var guide: String
    public var total: TimeInterval
    public var countdown: Countdown
    /// True once it reached zero: it rings until dismissed.
    public var done: Bool

    public var id: String { key }

    public init(key: String, label: String, guide: String, seconds: TimeInterval, at now: Date) {
        self.key = key
        self.label = label
        self.guide = guide
        total = seconds
        countdown = Countdown(seconds: seconds, from: now)
        done = false
    }

    public static func stepKey(guideID: String, step: Int) -> String { "\(guideID):\(step)" }

    public static func freeKey(_ id: UUID = UUID()) -> String { "free:\(id.uuidString.lowercased())" }

    /// A step timer's label: its `timer_label`, else the step's title, else "Étape N" (1-based).
    public static func stepLabel(timerLabel: String, title: String, index: Int) -> String {
        let label = timerLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        if !label.isEmpty { return label }
        let heading = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !heading.isEmpty { return heading }
        return CoreText.string("core.timer.step \(index + 1)")
    }

    public var isFree: Bool { key.hasPrefix("free:") }
    public var isPaused: Bool { countdown.isPaused }
    public var end: Date { countdown.end }

    public func remaining(at now: Date) -> TimeInterval {
        done ? 0 : countdown.remaining(at: now)
    }

    public func progress(at now: Date) -> Double {
        guard total > 0, !done else { return 1 }
        return min(1, max(0, 1 - remaining(at: now) / total))
    }

    public mutating func pause(at now: Date) {
        guard !done else { return }
        countdown.pause(at: now)
    }

    public mutating func resume(at now: Date) {
        guard !done else { return }
        countdown.resume(at: now)
    }

    /// "+1 min": more time on a running timer, or a fresh minute on a ringing one.
    public mutating func add(_ seconds: TimeInterval, at now: Date) {
        if done {
            done = false
            total = seconds
            countdown = Countdown(seconds: seconds, from: now)
        } else {
            total += seconds
            countdown.add(seconds, at: now)
        }
    }
}

/// Every kitchen timer of the device and the rules between them (`timers` in `local.json`).
public struct TimerBoard: Hashable, Sendable, Codable {
    public private(set) var timers: [KitchenTimer]

    public init(timers: [KitchenTimer] = []) {
        self.timers = timers
    }

    public enum StartResult: Hashable, Sendable {
        case started(KitchenTimer)
        /// A timer with this key is still running: « Cuisson des pâtes » tourne déjà.
        case alreadyRunning(KitchenTimer)
    }

    /// Starts a timer unless one with the same key is still running. A rung-out one with
    /// the same key is replaced.
    @discardableResult
    public mutating func start(key: String, label: String, guide: String, seconds: TimeInterval, at now: Date) -> StartResult {
        if let running = timers.first(where: { $0.key == key && !$0.done }) {
            return .alreadyRunning(running)
        }
        timers.removeAll { $0.key == key }
        let timer = KitchenTimer(key: key, label: label, guide: guide, seconds: seconds, at: now)
        timers.append(timer)
        return .started(timer)
    }

    public subscript(key: String) -> KitchenTimer? {
        timers.first { $0.key == key }
    }

    public mutating func update(_ key: String, _ change: (inout KitchenTimer) -> Void) {
        guard let i = timers.firstIndex(where: { $0.key == key }) else { return }
        change(&timers[i])
    }

    public mutating func pause(_ key: String, at now: Date) { update(key) { $0.pause(at: now) } }
    public mutating func resume(_ key: String, at now: Date) { update(key) { $0.resume(at: now) } }
    public mutating func add(_ seconds: TimeInterval, to key: String, at now: Date) {
        update(key) { $0.add(seconds, at: now) }
    }

    public mutating func remove(_ key: String) {
        timers.removeAll { $0.key == key }
    }

    /// Marks the timers that reached zero and returns them, once each, to ring and announce.
    public mutating func tick(at now: Date) -> [KitchenTimer] {
        var expired: [KitchenTimer] = []
        for i in timers.indices where !timers[i].done && timers[i].countdown.isFinished(at: now) {
            timers[i].done = true
            expired.append(timers[i])
        }
        return expired
    }

    public var isEmpty: Bool { timers.isEmpty }
    public var isRinging: Bool { timers.contains { $0.done } }
    public var ringing: [KitchenTimer] { timers.filter(\.done) }

    /// The timers still counting, the one ending first first; paused ones after them.
    public func running(at now: Date) -> [KitchenTimer] {
        timers.filter { !$0.done }.sorted { a, b in
            if a.isPaused != b.isPaused { return !a.isPaused }
            return a.remaining(at: now) < b.remaining(at: now)
        }
    }

    /// What the Now bar shows: a ringing timer first, else the one ending soonest.
    public func mostUrgent(at now: Date) -> KitchenTimer? {
        ringing.first ?? running(at: now).first
    }

    public var alarms: [(key: String, at: Date)] {
        timers.filter { !$0.done && !$0.isPaused }.map { ($0.key, $0.end) }
    }
}
