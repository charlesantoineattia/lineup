import SwiftUI
import XCTest

@testable import Lineup

/// Minuteurs, its empty state and "Nouveau minuteur" on the Mac (A15).
@MainActor
final class TimersSnapshots: XCTestCase {
    func testTimerScreens() throws {
        let model = AppModel.preview()
        model.timers.seedDemo()
        try snapshotScreen(.timers(.board), named: "timers-board", model: model)
        try snapshotScreen(.timers(.new), named: "timers-new", model: model)
        try snapshotScreen(.timers(.board), named: "timers-board-empty")
    }
}
