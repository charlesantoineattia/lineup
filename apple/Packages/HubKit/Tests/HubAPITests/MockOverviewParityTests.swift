import Foundation
import HubCore
import HubFixtures
import Testing
@testable import HubAPI

/// The mock builds `GET /overview` from its own items: on the fixtures' data and clock, it must
/// say what the server said (the `overview*.json` fixtures are the server's own answers), so
/// Today, the widgets and the menu bar look in mock mode as they will in production.
@Suite("MockServer overview parity")
struct MockOverviewParityTests {
    @Test("Each list of the overview is the server's", arguments: [
        ("overview", Scope.all), ("overview-pro", Scope.pro), ("overview-perso", Scope.perso),
    ])
    func sameAsTheServer(fixture: String, scope: Scope) async throws {
        let ours = try await fixedMock().send(Routes.overview(space: scope))
        let theirs = try Fixtures.decode(Overview.self, from: fixture)
        #expect(ours.space == theirs.space)
        #expect(ours.generatedAt == theirs.generatedAt)
        #expect(ours.counts == theirs.counts)
        expectSame(ours.attention, theirs.attention, "attention")
        expectSame(ours.running, theirs.running, "running")
        expectSame(ours.news, theirs.news, "news")
        expectSame(ours.sinceYesterday, theirs.sinceYesterday, "since_yesterday")
        expectSame(ours.ready, theirs.ready, "ready")
        #expect(ours.today.remindersLater.map(\.id) == theirs.today.remindersLater.map(\.id))
        #expect(ours.today.remindersLater.map(\.next) == theirs.today.remindersLater.map(\.next))
        #expect(ours.today.tasks.map(\.id) == theirs.today.tasks.map(\.id))
        #expect(ours.today.tasks.map(\.next) == theirs.today.tasks.map(\.next))
        #expect(ours.recentSessions.map(\.id) == theirs.recentSessions.map(\.id))
        #expect((ours.today.meals == nil) == (theirs.today.meals == nil))
    }

    private func expectSame(_ ours: [AttentionItem], _ theirs: [AttentionItem], _ list: String) {
        #expect(ours.map(\.itemID) == theirs.map(\.itemID), "\(list): ids")
        for (mine, server) in zip(ours, theirs) where mine != server {
            Issue.record("\(list) \(server.itemID): mock \(mine) != server \(server)")
        }
    }
}
