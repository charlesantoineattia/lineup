import Foundation
import HubAPI
import HubCore
import Testing
@testable import HubStore

@Suite("Demo mode")
struct DemoModeTests {
    private func defaults() -> UserDefaults {
        let name = "lineup.tests.demo.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test("A fresh install runs live, on the paired hub or the pairing screen")
    func offByDefault() {
        let defaults = defaults()
        #expect(!DemoMode.isOn(in: defaults))
        #expect(DemoMode.launchMode(arguments: [], defaults: defaults) == .live)
    }

    @Test("Choosing the demo runs the app on the fixtures, labelled as a demo, until it is left")
    func enterAndLeave() {
        let defaults = defaults()
        DemoMode.enter(in: defaults)
        let mode = DemoMode.launchMode(arguments: [], defaults: defaults)
        #expect(mode.isMock && mode.isDemo)
        #expect(mode == .mock(.demo))
        DemoMode.leave(in: defaults)
        #expect(DemoMode.launchMode(arguments: [], defaults: defaults) == .live)
    }

    @Test("The demo moves the fixtures to the real now, so nothing reads as weeks old")
    func demoClockIsLive() {
        #expect(MockOptions.demo.clock == .live)
        #expect(MockOptions.demo.scenario == .standard)
        #expect(MockOptions.demo.failures.isEmpty)
    }

    @Test("-HubMock 1 wins over the demo and is not labelled as one")
    func launchArgumentsWin() {
        let defaults = defaults()
        DemoMode.enter(in: defaults)
        let mode = DemoMode.launchMode(arguments: ["-HubMock", "1", "-HubMockClock", "fixed"], defaults: defaults)
        #expect(mode.isMock && !mode.isDemo)
        #expect(!HubMode.live.isDemo)
    }

    @Test("The demo serves every main list from the fixtures, with no server")
    func demoServesTheApp() async throws {
        let demo = MockHubClient(options: .demo)
        let overview = try await demo.send(Routes.overview())
        #expect(!overview.attention.isEmpty)
        _ = try await demo.send(Routes.Reminders.list(includePast: false))
        _ = try await demo.send(Routes.Dev.activity())
        _ = try await demo.send(Routes.Guides.list())
        _ = try await demo.send(Routes.Sessions.list())
        _ = try await demo.send(Routes.Knowledge.graph())
        _ = try await demo.send(Routes.Handoffs.list())
        _ = try await demo.send(Routes.Tasks.list())
        _ = try await demo.send(Routes.Meals.day("2026-11-26"))
        _ = try await demo.send(Routes.FollowUps.list())
        _ = try await demo.send(Routes.Sentinel.overview())
        _ = try await demo.send(Routes.Autonomy.overview())
    }

    @Test("The demo shows every feature: /about lists none to hide, /features has every screen on")
    func demoShowsEveryFeature() async throws {
        let demo = MockHubClient(options: .demo)
        let about = try await demo.send(Routes.Hub.about())
        #expect(about.features == nil, "a hub that lists no features hides none")
        let features = try await demo.send(Routes.Features.list()).features
        #expect(!features.isEmpty)
        #expect(features.filter { $0.feature != nil }.allSatisfy { $0.on && $0.served })
    }
}
