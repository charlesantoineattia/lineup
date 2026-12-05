import Foundation

/// A countdown kept by its end instant, so it holds through a locked screen and a relaunch.
/// Pausing stores what is left; resuming computes a new end from it.
public struct Countdown: Hashable, Sendable, Codable {
    public private(set) var end: Date
    public private(set) var paused: TimeInterval?

    public init(seconds: TimeInterval, from now: Date) {
        end = now.addingTimeInterval(seconds)
        paused = nil
    }

    public init(end: Date, paused: TimeInterval? = nil) {
        self.end = end
        self.paused = paused
    }

    public var isPaused: Bool { paused != nil }

    public func remaining(at now: Date) -> TimeInterval {
        paused ?? max(0, end.timeIntervalSince(now))
    }

    public func isFinished(at now: Date) -> Bool { remaining(at: now) <= 0 }

    public mutating func pause(at now: Date) {
        guard paused == nil else { return }
        paused = remaining(at: now)
    }

    public mutating func resume(at now: Date) {
        guard let left = paused else { return }
        end = now.addingTimeInterval(left)
        paused = nil
    }

    public mutating func add(_ seconds: TimeInterval, at now: Date) {
        if let left = paused {
            paused = left + seconds
        } else {
            end = max(end, now).addingTimeInterval(seconds)
        }
    }
}
