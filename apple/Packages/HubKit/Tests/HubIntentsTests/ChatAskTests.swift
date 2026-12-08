import Foundation
import HubAPI
import HubCore
import HubFixtures
import Testing

@testable import HubIntents

/// "Dis Siri, demande à Lineup…": the message, the bounded wait, what Siri says.
@Suite("Ask the assistant")
struct ChatAskTests {
    private func mock(answeringAfter seconds: TimeInterval) async -> MockHubClient {
        let mock = MockHubClient(options: .fixed)
        await mock.server.setChatAnswerDelay(seconds)
        return mock
    }

    private func ask(_ mock: MockHubClient, budget: Duration = .seconds(5)) -> ChatAsk {
        ChatAsk(client: mock, budget: budget, interval: .milliseconds(10)) { message throws(APIError) in
            try await mock.send(Routes.Chat.send(message, idempotencyKey: "k-\(message.text ?? "")"))
        }
    }

    @Test func aReplyInTimeIsSaid() async throws {
        let mock = await mock(answeringAfter: 0)
        let outcome = try await ask(mock).run("  Quel temps demain ?  ")
        guard case .replied(let reply) = outcome else { Issue.record("not replied: \(outcome)"); return }
        #expect(!reply.text.isEmpty && reply.waiting == 0)
        let sent = await mock.recordedRequests().first { $0.path == "/chat/messages" && $0.method == "POST" }
        let body = try #require(sent?.body.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] })
        #expect(body["text"] as? String == "Quel temps demain ?")
    }

    /// A locked device sends, says so to the hub, and never waits for the reply.
    @Test func aLockedDeviceOnlySends() async throws {
        let mock = await mock(answeringAfter: 0)
        #expect(try await ask(mock).run("Lis mes derniers mails", locked: true) == .sentLocked)
        let sent = await mock.recordedRequests().filter { $0.path.hasPrefix("/chat/") }
        #expect(sent.map(\.path) == ["/chat/messages"])
        let body = try #require(sent.first?.body.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] })
        #expect(body["locked"] as? Bool == true)
    }

    @Test func anUnlockedMessageSaysNothingOfTheLock() async throws {
        let mock = await mock(answeringAfter: 0)
        _ = try await ask(mock).run("Bonjour")
        let sent = await mock.recordedRequests().first { $0.path == "/chat/messages" }
        let body = try #require(sent?.body.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] })
        #expect(body["locked"] == nil)
    }

    @Test func aLongTurnIsAnsweredInTheApp() async throws {
        let mock = await mock(answeringAfter: 60)
        #expect(try await ask(mock, budget: .milliseconds(50)).run("Résume mes mails") == .later)
    }

    @Test func noNetworkQueuesTheMessage() async throws {
        let mock = await mock(answeringAfter: 0)
        let queued = ChatAsk(client: mock, interval: .milliseconds(10)) { _ throws(APIError) in nil }
        #expect(try await queued.run("Bonjour") == .queued)
    }

    @Test func theReplyLeavesProgressOutAndCountsTheCard() {
        let now = Fixtures.now
        let card = ChatMessage(
            id: "m_4", seq: 4, role: .assistant, kind: .proposals, createdAt: now, turn: "t_1",
            items: [
                ChatItem(number: 1, rev: "a", summary: "Classer", read: .others, status: .pending),
                ChatItem(number: 2, rev: "b", summary: "Classer", read: .others, status: .done),
            ])
        let messages = [
            ChatMessage(id: "m_1", seq: 1, role: .user, text: "Classe mes factures", createdAt: now, turn: "t_1"),
            ChatMessage(id: "m_2", seq: 2, role: .assistant, kind: .progress, text: "Je lis", createdAt: now, turn: "t_1"),
            ChatMessage(id: "m_3", seq: 3, role: .assistant, text: "J’ai trouvé **2 factures** : [EDF](https://example.org).", createdAt: now, turn: "t_1"),
            card,
            ChatMessage(id: "m_5", seq: 5, role: .assistant, text: "Autre chose", createdAt: now, turn: "t_2"),
        ]
        let reply = ChatAsk.reply(in: messages, turn: "t_1")
        #expect(reply == ChatAsk.Reply(text: "J’ai trouvé 2 factures : EDF.", waiting: 1))
    }

    @Test func markdownIsSpokenPlain() {
        #expect(ChatAsk.spoken("# Titre\n- **un**\n- *deux*\n> cité") == "Titre\nun\ndeux\ncité")
        let long = ChatAsk.spoken(String(repeating: "Une phrase. ", count: 100), limit: 40)
        #expect(long.count <= 41 && long.hasSuffix("…"))
    }

    @Test func whatIsSpoken() {
        let reply = ChatAsk.Outcome.replied(.init(text: "Il fera beau.", waiting: 2))
        let open = AskAssistantSpeech(outcome: reply, name: "Sam")
        #expect(open.dialog == "Il fera beau.\n2 actions attendent ton accord dans Lineup.")
        #expect(open.snippet == "Il fera beau.")
        // A locked device: no reply text, no snippet, whatever the settings.
        let locked = AskAssistantSpeech(outcome: .sentLocked, name: "Sam")
        #expect(locked.dialog == "C’est envoyé, je te réponds dans Lineup." && locked.snippet == nil)
        #expect(AskAssistantSpeech(outcome: .later, name: "Sam").dialog.contains("Sam te répond dans Lineup"))
        #expect(AskAssistantSpeech(outcome: .queued, name: "Sam").dialog.hasPrefix("Pas de réseau"))
    }
}
