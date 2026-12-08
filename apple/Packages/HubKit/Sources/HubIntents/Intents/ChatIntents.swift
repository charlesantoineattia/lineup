import AppIntents
import Foundation
import HubAPI
import HubCore
import SwiftUI

#if canImport(UIKit)
    import UIKit
#endif

/// "Dis Siri, demande à Lineup…": a message to the assistant in the app's chat, from Siri,
/// Shortcuts, Spotlight or the Action button, on the iPhone, the iPad and the Mac. Siri asks
/// what to say when the phrase did not, waits a little for the reply and says it; a reply that
/// takes longer comes in Lineup. Actions waiting for the user's go are never approved by voice:
/// Siri says they are there and offers to open the chat on their card.
public struct AskAssistantIntent: AppIntent {
    public static let title: LocalizedStringResource = "Envoyer un message à l’assistant"
    public static let description = IntentDescription("Écris à l’assistant dans la discussion de Lineup, et entends sa réponse.")
    public static let supportedModes: IntentModes = [.background, .foreground(.dynamic)]
    /// Sending works from the Lock Screen; what the reply says follows "Masquer les titres"
    /// there (`speaksReply`).
    public static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @Parameter(title: "Message")
    public var text: String?

    public init() {}

    public init(text: String) {
        self.text = text
    }

    public static var parameterSummary: some ParameterSummary {
        Summary("Envoyer \(\.$text) à l’assistant")
    }

    public func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        let runtime = IntentRuntime.current()
        guard runtime.isConnected else { throw IntentFailure.unpaired }
        try runtime.require(.chat)
        let name = AssistantName.saved
        var words = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if words.isEmpty {
            words = try await $text.requestValue(IntentDialog(stringLiteral: WidgetCopy.string("widgets.ask.prompt \(name)")))
                ?? ""
        }
        guard !words.isEmpty else {
            throw $text.needsValueError(IntentDialog(stringLiteral: WidgetCopy.string("widgets.ask.prompt \(name)")))
        }
        let label = WidgetCopy.string("widgets.ask.outbox \(name)")
        let ask = ChatAsk(client: runtime.repository.client) { message throws(APIError) in
            switch try await runtime.write(Routes.Chat.send(message, idempotencyKey: UUID().uuidString.lowercased()), label: label) {
            case .sent(let sent): sent
            case .pending: nil
            }
        }
        let outcome: ChatAsk.Outcome
        do {
            outcome = try await ask.run(words)
        } catch {
            throw IntentFailure.unavailable
        }
        let speaks = await Self.speaksReply(runtime)
        let said = AskAssistantSpeech(outcome: outcome, name: name, speaksReply: speaks)
        if case .replied(let reply) = outcome, reply.waiting > 0 {
            // Never approved by voice: the card is opened, and the user taps there.
            do {
                try await continueInForeground(IntentDialog(stringLiteral: said.dialog + "\n" + WidgetCopy.string("widgets.ask.open")))
                PendingLink.post(HubLinks.chat)
            } catch {}
        }
        return .result(dialog: IntentDialog(stringLiteral: said.dialog)) {
            AskAssistantSnippet(name: name, text: said.snippet)
        }
    }

    /// Whether Siri may read the reply: not on a locked device when the user hides work titles
    /// (the same rule as the notifications and the widgets).
    static func speaksReply(_ runtime: IntentRuntime) async -> Bool {
        guard await runtime.preferences.hideWorkTitles else { return true }
        #if canImport(UIKit)
            return await MainActor.run { UIApplication.shared.isProtectedDataAvailable }
        #else
            return true
        #endif
    }
}

/// What Siri says and shows for an outcome, worked out apart so it can be tested.
public struct AskAssistantSpeech: Sendable, Equatable {
    public var dialog: String
    public var snippet: String?

    public init(outcome: ChatAsk.Outcome, name: String, speaksReply: Bool) {
        switch outcome {
        case .queued:
            dialog = WidgetCopy.string("widgets.ask.queued")
            snippet = nil
        case .later:
            dialog = WidgetCopy.string("widgets.ask.later \(name)")
            snippet = nil
        case .failed:
            dialog = WidgetCopy.string("widgets.ask.failed")
            snippet = nil
        case .replied(let reply):
            var lines: [String] = []
            if speaksReply, !reply.text.isEmpty {
                lines.append(reply.text)
            } else {
                lines.append(WidgetCopy.string("widgets.ask.hidden \(name)"))
            }
            if reply.waiting == 1 {
                lines.append(WidgetCopy.string("widgets.ask.waiting.one"))
            } else if reply.waiting > 1 {
                lines.append(WidgetCopy.string("widgets.ask.waiting.many \(reply.waiting)"))
            }
            dialog = lines.joined(separator: "\n")
            snippet = speaksReply && !reply.text.isEmpty ? reply.text : nil
        }
    }
}

/// The reply under Siri: the assistant's name and what it said.
struct AskAssistantSnippet: View {
    let name: String
    let text: String?

    var body: some View {
        if let text {
            VStack(alignment: .leading, spacing: 6) {
                Label(name, systemImage: "sparkles")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(text)
                    .font(.body)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
    }
}

/// The control "Parler à l’assistant" (Control Center, the Action button, the Lock Screen):
/// opens the chat with a voice message already recording.
public struct TalkToAssistantIntent: AppIntent {
    public static let title: LocalizedStringResource = "Parler à l’assistant"
    public static let description = IntentDescription("Ouvre la discussion de Lineup, micro ouvert.")
    public static let isDiscoverable = false
    public static let supportedModes: IntentModes = .foreground(.immediate)

    public init() {}

    public func perform() async throws -> some IntentResult {
        VoiceRequest.post()
        return PendingLink.open(HubLinks.chat)
    }
}

/// Opens the app's chat (a notification, a suggestion, Siri after a reply with a card).
public struct OpenChatIntent: AppIntent {
    public static let title: LocalizedStringResource = "Ouvrir la discussion"
    public static let isDiscoverable = false
    public static let supportedModes: IntentModes = .foreground(.immediate)

    public init() {}

    public func perform() async throws -> some IntentResult {
        PendingLink.open(HubLinks.chat)
    }
}
