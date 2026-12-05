import Foundation

#if os(iOS)
    import ActivityKit
#endif

/// The one Live Activity for every kitchen timer (DESIGN §11.2). Builds on every platform so the
/// Mac snapshots can draw it; only the `ActivityAttributes` conformance is iOS's.
public struct TimersActivityAttributes: Codable, Hashable, Sendable {
    /// The soonest timer and up to three others, plus how many more there are.
    public static let shownTimers = 4

    public struct ContentState: Codable, Hashable, Sendable {
        public struct Timer: Codable, Hashable, Sendable, Identifiable {
            public var key: String
            public var label: String
            /// The guide's title, empty for a free timer.
            public var guide: String
            /// `end − total`, so the ring can tick from the start to the end.
            public var start: Date
            public var end: Date
            public var pausedRemaining: TimeInterval?
            public var ringing: Bool

            public var id: String { key }

            public init(
                key: String, label: String, guide: String = "", start: Date, end: Date,
                pausedRemaining: TimeInterval? = nil, ringing: Bool = false
            ) {
                self.key = key
                self.label = label
                self.guide = guide
                self.start = start
                self.end = end
                self.pausedRemaining = pausedRemaining
                self.ringing = ringing
            }

            public var isPaused: Bool { pausedRemaining != nil }

            public var countdown: ClosedRange<Date>? {
                guard !ringing, !isPaused, end > start else { return nil }
                return start...end
            }

            public func elapsedFraction(at now: Date) -> Double {
                if ringing { return 1 }
                let total = end.timeIntervalSince(start)
                guard total > 0 else { return 0 }
                let remaining = pausedRemaining ?? end.timeIntervalSince(now)
                return min(1, max(0, 1 - remaining / total))
            }
        }

        /// Ringing first, then the running ones soonest first, then the paused ones.
        public var timers: [Timer]
        /// Timers beyond the shown ones: "+2".
        public var more: Int

        public init(timers: [Timer], more: Int = 0) {
            self.timers = timers
            self.more = more
        }

        /// What to draw once the system marks the activity stale, which it does at the lead timer's
        /// end: that timer reads as ringing even while the app is suspended and cannot say so.
        public func shown(isStale: Bool, at now: Date = .now) -> Self {
            guard isStale, var lead, !lead.ringing, !lead.isPaused, lead.end <= now.addingTimeInterval(1) else { return self }
            lead.ringing = true
            var state = self
            state.timers[0] = lead
            return state
        }

        public var lead: Timer? { timers.first }
        public var others: ArraySlice<Timer> { timers.dropFirst() }
        public var isRinging: Bool { lead?.ringing == true }
    }

    public init() {}

    /// `hub://timers`: the Minuteurs sheet.
    public static let url = URL(string: "hub://timers")
}

#if os(iOS)
    extension TimersActivityAttributes: ActivityAttributes {}
#endif
