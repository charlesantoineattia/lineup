import Foundation
import Testing
@testable import HubCore

@Suite("remaining, kitchen timers and their rules")
struct TimerTests {
    let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("A paused countdown keeps what was left (remaining({paused: 12}) of the web app)")
    func pausedKeepsItsRemaining() {
        let countdown = Countdown(end: Date(timeIntervalSince1970: 0), paused: 12)
        #expect(countdown.remaining(at: Date(timeIntervalSince1970: 1e9)) == 12)
    }

    @Test func countdownByEndInstant() {
        var countdown = Countdown(seconds: 60, from: start)
        #expect(countdown.remaining(at: start.addingTimeInterval(20)) == 40)
        countdown.pause(at: start.addingTimeInterval(20))
        #expect(countdown.remaining(at: start.addingTimeInterval(500)) == 40)
        countdown.pause(at: start.addingTimeInterval(600))
        #expect(countdown.remaining(at: start.addingTimeInterval(600)) == 40)
        countdown.resume(at: start.addingTimeInterval(500))
        #expect(countdown.end == start.addingTimeInterval(540))
        #expect(!countdown.isFinished(at: start.addingTimeInterval(539)))
        #expect(countdown.isFinished(at: start.addingTimeInterval(540)))
        #expect(countdown.remaining(at: start.addingTimeInterval(9999)) == 0)
        countdown.add(30, at: start.addingTimeInterval(530))
        #expect(countdown.end == start.addingTimeInterval(570))
        countdown.add(30, at: start.addingTimeInterval(1000))
        #expect(countdown.end == start.addingTimeInterval(1030))
    }

    @Test func aRunningKeyIsNotStartedTwice() {
        var board = TimerBoard()
        let key = KitchenTimer.stepKey(guideID: "batch", step: 1)
        #expect(key == "batch:1")
        guard case .started = board.start(key: key, label: "Riz", guide: "Batch cooking", seconds: 660, at: start) else {
            Issue.record("first start refused")
            return
        }
        guard case .alreadyRunning(let running) = board.start(key: key, label: "Riz", guide: "Batch cooking", seconds: 660, at: start) else {
            Issue.record("second start accepted")
            return
        }
        #expect(running.label == "Riz")
        #expect(board.timers.count == 1)
    }

    @Test func expiryRingsOnceThenARestartReplacesIt() {
        var board = TimerBoard()
        board.start(key: "batch:1", label: "Riz", guide: "Batch cooking", seconds: 60, at: start)
        board.start(key: "free:a", label: "Œufs", guide: "", seconds: 300, at: start)
        #expect(board.tick(at: start.addingTimeInterval(59)).isEmpty)
        let expired = board.tick(at: start.addingTimeInterval(60))
        #expect(expired.map(\.key) == ["batch:1"])
        #expect(board.tick(at: start.addingTimeInterval(61)).isEmpty)
        #expect(board.isRinging)
        #expect(board.mostUrgent(at: start.addingTimeInterval(61))?.key == "batch:1")
        #expect(board["batch:1"]?.remaining(at: start) == 0)
        #expect(board["batch:1"]?.progress(at: start) == 1)
        guard case .started = board.start(key: "batch:1", label: "Riz", guide: "Batch cooking", seconds: 60, at: start.addingTimeInterval(70)) else {
            Issue.record("a rung-out key should start again")
            return
        }
        #expect(board.timers.count == 2 && !board.isRinging)
    }

    @Test func pauseResumeAndPlusOneMinute() {
        var board = TimerBoard()
        board.start(key: "free:a", label: "Pâtes", guide: "", seconds: 600, at: start)
        board.pause("free:a", at: start.addingTimeInterval(100))
        #expect(board["free:a"]?.isPaused == true)
        #expect(board.alarms.isEmpty)
        board.resume("free:a", at: start.addingTimeInterval(200))
        #expect(board.alarms.map(\.at) == [start.addingTimeInterval(700)])
        let progress = board["free:a"]!.progress(at: start.addingTimeInterval(200))
        #expect(abs(progress - 1.0 / 6) < 1e-9)

        board.add(60, to: "free:a", at: start.addingTimeInterval(200))
        #expect(board["free:a"]?.total == 660)
        #expect(board["free:a"]?.end == start.addingTimeInterval(760))

        _ = board.tick(at: start.addingTimeInterval(760))
        board.add(60, to: "free:a", at: start.addingTimeInterval(800))
        let snoozed = board["free:a"]!
        #expect(!snoozed.done && snoozed.total == 60 && snoozed.end == start.addingTimeInterval(860))

        board.remove("free:a")
        #expect(board.isEmpty)
    }

    @Test func runningOrderAndTheNowBar() {
        var board = TimerBoard()
        board.start(key: "free:long", label: "Ragoût", guide: "", seconds: 3600, at: start)
        board.start(key: "free:short", label: "Œufs", guide: "", seconds: 360, at: start)
        board.start(key: "free:paused", label: "Pain", guide: "", seconds: 60, at: start)
        board.pause("free:paused", at: start)
        #expect(board.running(at: start).map(\.key) == ["free:short", "free:long", "free:paused"])
        #expect(board.mostUrgent(at: start)?.label == "Œufs")
    }

    @Test func stepLabels() {
        #expect(KitchenTimer.stepLabel(timerLabel: "Riz", title: "Cuire", index: 1) == "Riz")
        #expect(KitchenTimer.stepLabel(timerLabel: " ", title: "Cuire le riz", index: 1) == "Cuire le riz")
        #expect(KitchenTimer.stepLabel(timerLabel: "", title: "", index: 2) == "Étape 3".nbsp)
        let key = KitchenTimer.freeKey(UUID(uuidString: "E621E1F8-C36C-495A-93FC-0C247A3E6E5F")!)
        #expect(key == "free:e621e1f8-c36c-495a-93fc-0c247a3e6e5f")
        #expect(KitchenTimer(key: key, label: "x", guide: "", seconds: 1, at: start).isFree)
    }

    @Test func theBoardSurvivesARelaunch() {
        var board = TimerBoard()
        board.start(key: "batch:1", label: "Riz", guide: "Batch cooking", seconds: 660, at: start)
        board.pause("batch:1", at: start.addingTimeInterval(60))
        let back = PlanFixtures.decode(PlanFixtures.encode(board), as: TimerBoard.self)
        #expect(back == board)
        #expect(back["batch:1"]?.remaining(at: start.addingTimeInterval(9000)) == 600)
    }
}
