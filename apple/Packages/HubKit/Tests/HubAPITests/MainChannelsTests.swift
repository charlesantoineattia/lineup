import Foundation
import HubCore
import HubFixtures
import Testing

@testable import HubAPI

@Suite("The main chats: where the assistant writes by itself and asks its questions")
struct MainChannelsTests {
    @Test("Read and set in French, the main chats as a list")
    func endpoints() throws {
        let read = Routes.MainChannels.get()
        #expect(read.method == .get)
        #expect(read.path == "/main-channels")
        #expect(query(read) == ["lang": "fr"])
        let set = Routes.MainChannels.set(["lineup", "whatsapp"])
        #expect(set.method == .put)
        #expect(set.path == "/main-channels")
        #expect(query(set) == ["lang": "fr"])
        #expect(bodyObject(set.body) as? [String: [String]] == ["main": ["lineup", "whatsapp"]])
    }

    @Test("The hub's answer decodes, a chat a later hub adds included")
    func decoding() throws {
        let state = try HubJSON.decoder().decode(MainChannels.self, from: Fixtures.data("main-channels"))
        #expect(state.channels.map(\.id) == ["lineup", "whatsapp", "telegram"])
        #expect(state.main == ["lineup", "whatsapp"])
        #expect(state.defaultMain == ["whatsapp", "lineup"])
        #expect(state.chosenInApp)
        #expect(state.channels[2].missing == "Il faut TELEGRAM_BOT_TOKEN sur le serveur.")
        let later = Data(
            #"{"channels": [{"id": "signal", "label": "Signal", "configured": true, "main": true, "missing": null}], "main": ["signal"], "default": [], "chosen_in_app": false, "updated_at": null, "updated_by": null}"#
                .utf8)
        #expect(try HubJSON.decoder().decode(MainChannels.self, from: later).channels.first?.label == "Signal")
    }

    @Test("A choice needs two configured chats, and the last one on stays on")
    func choice() throws {
        let state = try HubJSON.decoder().decode(MainChannels.self, from: Fixtures.data("main-channels"))
        #expect(state.hasChoice)
        #expect(!state.isLastOn(state.channels[0]))
        let one = state.turning("whatsapp", on: false)
        #expect(one.main == ["lineup"])
        #expect(one.isLastOn(one.channels[0]))
        #expect(!one.isLastOn(one.channels[1]))
        #expect(!one.isLastOn(one.channels[2]))
        let single = MainChannels(channels: [state.channels[0], state.channels[2]])
        #expect(!single.hasChoice)
    }

    @Test("The mock hub keeps the choice and refuses none or an unconfigured chat")
    func mock() async throws {
        let mock = fixedMock()
        let start = try await mock.send(Routes.MainChannels.get())
        #expect(start.main == ["lineup", "whatsapp"])
        #expect(!start.chosenInApp)
        let lineupOnly = try await mock.send(Routes.MainChannels.set(["lineup"]))
        #expect(lineupOnly.main == ["lineup"])
        #expect(lineupOnly.chosenInApp)
        #expect(try await mock.send(Routes.MainChannels.get()).main == ["lineup"])
        await #expect(throws: APIError.invalid(field: "main", detail: "Keep at least one main channel.")) {
            try await mock.send(Routes.MainChannels.set([]))
        }
        await #expect(throws: APIError.invalid(field: "main", detail: "Not a configured channel: telegram.")) {
            try await mock.send(Routes.MainChannels.set(["lineup", "telegram"]))
        }
    }

    @Test("The route names its feature, so an older hub's 404 hides the setting")
    func feature() async {
        #expect(HubFeature(rootPath: "/main-channels") == .mainChannels)
        #expect(HubFeature(rawValue: "main_channels") == .mainChannels)
        let mock = MockHubClient(options: MockOptions(failures: [MockFailure("GET /main-channels", .notFound)]))
        let seen = FeatureEvents()
        let client = FeatureWatchingClient(mock) { feature, served in await seen.add(feature, served) }
        _ = try? await client.send(Routes.MainChannels.get())
        #expect(await seen.events == [FeatureEvents.Event(feature: .mainChannels, served: false)])
    }
}
