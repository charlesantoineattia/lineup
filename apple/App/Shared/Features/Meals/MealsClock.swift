import Foundation
import HubAPI
import HubCore

/// "Now" and "today" for the journal. On `-HubMockClock fixed` the mock serves the fixtures'
/// day, so the journal opens on that day too instead of the real one.
enum MealsClock {
    static func now(mode: HubMode) -> Date {
        if case .mock(let options) = mode, case .fixed(let date) = options.clock { return date }
        return HubClock.now
    }

    static func today(mode: HubMode) -> LocalDay {
        LocalDay(now(mode: mode), in: .current)
    }
}
