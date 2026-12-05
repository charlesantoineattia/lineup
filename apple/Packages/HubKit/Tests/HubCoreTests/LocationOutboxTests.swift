import Foundation
import HubCore
import Testing

private let morning = Date(timeIntervalSince1970: 1_796_357_460)  // 2026-12-04T04:11:00Z
private let afternoon = morning.addingTimeInterval(13 * 3600)

private func fix(_ at: Date, source: LocationSource = .significant) -> LocationFix {
    LocationFix(latitude: 48.85, longitude: 2.35, accuracyM: 65, recordedAt: at, source: source)
}

@Test func aFailedPositionStaysQueuedUntilTheHubTakesIt() throws {
    var outbox = LocationOutbox()
    let queued = outbox.add(fix(afternoon))
    #expect(queued)
    let report = try #require(outbox.next)
    outbox.settle(report, .failed)
    #expect(outbox.next == report && outbox.pendingCount == 1)
    outbox.settle(report, .sent)
    #expect(outbox.isEmpty && outbox.sentFixAt == afternoon)
}

@Test func theCachedFixIOSHandsOutAgainIsNeverSentTwice() {
    var outbox = LocationOutbox()
    outbox.add(fix(afternoon))
    outbox.settle(.fix(fix(afternoon)), .sent)
    // startMonitoringSignificantLocationChanges delivers the last known fix first.
    let cachedQueued = outbox.add(fix(morning))
    #expect(!cachedQueued)
    let sameQueued = outbox.add(fix(afternoon))
    #expect(!sameQueued)
    #expect(outbox.isEmpty)
    // A newer queued fix replaces an older one not sent yet.
    outbox.add(fix(afternoon.addingTimeInterval(60)))
    let olderQueued = outbox.add(fix(afternoon.addingTimeInterval(30)))
    #expect(!olderQueued)
    outbox.add(fix(afternoon.addingTimeInterval(120)))
    #expect(outbox.fix?.recordedAt == afternoon.addingTimeInterval(120) && outbox.pendingCount == 1)
}

@Test func crossingsComeFromStateChangesNotFromTheFirstStateSeen() {
    var outbox = LocationOutbox()
    // Watching starts at home: nothing crossed, nothing sent.
    let firstSeen = outbox.zone("home", inside: true, at: morning, position: nil)
    #expect(firstSeen == nil)
    // iOS reports the same state again (a re-registered region, a duplicate callback).
    let sameAgain = outbox.zone("home", inside: true, at: morning, position: nil)
    #expect(sameAgain == nil)
    let left = outbox.zone("home", inside: false, at: afternoon, position: fix(afternoon, source: .region))
    #expect(left?.kind == .exit && left?.zone == "home")
    let exitAgain = outbox.zone("home", inside: false, at: afternoon, position: nil)
    #expect(exitAgain == nil)
    #expect(outbox.pendingCount == 1)
}

@Test func crossingsGoFirstInOrderThenThePosition() {
    var outbox = LocationOutbox()
    outbox.zone("home", inside: true, at: morning, position: nil)
    outbox.zone("spot", inside: false, at: morning, position: nil)
    outbox.add(fix(afternoon.addingTimeInterval(600)))
    let exit = outbox.zone("home", inside: false, at: afternoon, position: fix(afternoon, source: .region))!
    let enter = outbox.zone("spot", inside: true, at: afternoon.addingTimeInterval(300), position: nil)!
    #expect(outbox.next == .transition(exit))
    outbox.settle(.transition(exit), .sent)
    #expect(outbox.next == .transition(enter))
    outbox.settle(.transition(enter), .refused)
    #expect(outbox.next == .fix(fix(afternoon.addingTimeInterval(600))))
    #expect(outbox.sentFixAt == afternoon)
}

@Test func aRegionPositionSentWithACrossingDropsAnOlderQueuedFix() {
    var outbox = LocationOutbox()
    outbox.zone("home", inside: true, at: morning, position: nil)
    outbox.add(fix(morning))
    let exit = outbox.zone("home", inside: false, at: afternoon, position: fix(afternoon, source: .region))!
    outbox.settle(.transition(exit), .sent)
    #expect(outbox.isEmpty)
}

@Test func zonesTheHubDroppedAreForgotten() {
    var outbox = LocationOutbox()
    outbox.zone("old-spot", inside: true, at: morning, position: nil)
    outbox.zone("old-spot", inside: false, at: afternoon, position: nil)
    outbox.zone("home", inside: true, at: morning, position: nil)
    outbox.keepZones(["home"])
    #expect(outbox.isEmpty && outbox.inside == ["home": true])
}

@Test func theOutboxSurvivesARelaunch() throws {
    var outbox = LocationOutbox()
    outbox.zone("home", inside: true, at: morning, position: nil)
    outbox.zone("home", inside: false, at: afternoon, position: fix(afternoon, source: .region))
    outbox.add(fix(afternoon.addingTimeInterval(60)))
    let data = try JSONEncoder().encode(outbox)
    #expect(try JSONDecoder().decode(LocationOutbox.self, from: data) == outbox)
}

@Test func theQueueKeepsTheLatestCrossingsOnly() {
    var outbox = LocationOutbox()
    outbox.zone("home", inside: true, at: morning, position: nil)
    for minute in 1...(LocationOutbox.maxTransitions + 5) {
        outbox.zone("home", inside: minute.isMultiple(of: 2), at: morning.addingTimeInterval(Double(minute) * 60), position: nil)
    }
    #expect(outbox.transitions.count == LocationOutbox.maxTransitions)
    #expect(outbox.transitions.last?.at == morning.addingTimeInterval(Double(LocationOutbox.maxTransitions + 5) * 60))
}
