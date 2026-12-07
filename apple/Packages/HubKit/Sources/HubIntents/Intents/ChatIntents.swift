import AppIntents
import Foundation
import HubAPI
import HubCore

/// "Demander à Lineup": a message to the assistant in the app's chat, from Siri, Shortcuts or the
/// Action button, without opening the app. The reply arrives in the chat (and as a notification
/// while the chat is closed).
public struct AskAssistantIntent: AppIntent {
    public static let title: LocalizedStringResource = "Écrire à l’assistant"
    public static let description = IntentDescription("Envoie un message à l’assistant dans la discussion de Lineup.")
    public static let supportedModes: IntentModes = .background
    public static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Message", requestValueDialog: "Que veux-tu demander ?")
    public var text: String

    public init() {}

    public init(text: String) {
        self.text = text
    }

    public static var parameterSummary: some ParameterSummary {
        Summary("Demander \(\.$text)")
    }

    public func perform() async throws -> some IntentResult & ProvidesDialog {
        let runtime = IntentRuntime.current()
        guard runtime.isConnected else { throw IntentFailure.unpaired }
        try runtime.require(.chat)
        let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty else { throw $text.needsValueError("Que veux-tu demander ?") }
        let body = ChatMessageIn(text: String(message.prefix(ChatMessageIn.textLimit)))
        let label = "Message à l’assistant · \(message)"
        do {
            switch try await runtime.write(Routes.Chat.send(body, idempotencyKey: UUID().uuidString.lowercased()), label: label) {
            case .sent:
                return .result(dialog: "C’est envoyé : la réponse arrive dans la discussion.")
            case .pending:
                return .result(dialog: "Pas de réseau : ton message partira dès que possible.")
            }
        } catch {
            throw IntentFailure.unavailable
        }
    }
}
