import Foundation
import Synchronization

/// The clock every age, due state and "today" of the app reads: the system's, unless
/// something pins it. Mock mode pins it to the fixtures' instant (`Fixtures.pinClock()`),
/// so screens computed from it show the data as it was meant to be seen.
public enum HubClock {
    private static let provider = Mutex<@Sendable () -> Date>({ Date() })

    public static var now: Date {
        let read = provider.withLock { $0 }
        return read()
    }

    public static func set(_ now: @escaping @Sendable () -> Date) {
        provider.withLock { $0 = now }
    }

    /// Now, read at a `TimelineView`'s tick: the tick only says when to read again, so a pinned
    /// clock (a capture, a test) stays pinned.
    public static func now(after _: Date) -> Date { now }

    /// Frozen at `date`.
    public static func pin(at date: Date) {
        set { date }
    }

    /// Back to the system clock.
    public static func reset() {
        set { Date() }
    }

    /// The day it is now in `timeZone`.
    public static func today(in timeZone: TimeZone) -> LocalDay {
        LocalDay(now, in: timeZone)
    }
}
