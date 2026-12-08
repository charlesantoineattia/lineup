import HubCore
import HubDesign
import SwiftUI

extension View {
    /// The links of a chat message go through `LinkCheck`: clean ones open at once, in-app
    /// ones open their screen, the others ask first with the site they really lead to.
    func guardsLinks(of message: ChatMessage) -> some View {
        modifier(LinkGuard(message: message))
    }
}

private struct LinkGuard: ViewModifier {
    let message: ChatMessage
    @Environment(ChatStore.self) private var store
    @Environment(\.openURL) private var openOutside
    @State private var asking: Asking?

    struct Asking: Identifiable {
        let id = UUID()
        let url: URL
        let verdict: LinkCheck.Verdict
    }

    func body(content: Content) -> some View {
        content
            .environment(\.openURL, OpenURLAction(handler: handle))
            .alert(
                title, isPresented: Binding { asking != nil } set: { if !$0 { asking = nil } }, presenting: asking
            ) { asking in
                Button(ChatCopy.string("chat.link.open")) {
                    store.opened(asking.verdict.host)
                    openOutside(asking.url)
                }
                Button(ChatCopy.string("chat.link.cancel"), role: .cancel) {}
            } message: { asking in
                Text(Self.explanation(asking.verdict))
            }
            .sensoryFeedback(.warning, trigger: asking?.id) { _, new in new != nil }
    }

    private var title: String {
        guard let host = asking?.verdict.host else { return ChatCopy.string("chat.link.leads.unknown") }
        return ChatCopy.text("chat.link.leads \(host)")
    }

    static func explanation(_ verdict: LinkCheck.Verdict) -> String {
        (verdict.reasons.map { ChatCopy.string("chat.link.reason.\($0.rawValue)") } + [ChatCopy.string("chat.link.check")])
            .joined(separator: "\n")
    }

    private func handle(_ url: URL) -> OpenURLAction.Result {
        let verdict = store.checkLink(url, text: Self.shownText(of: url, in: message.text), in: message)
        switch verdict.action {
        case .open:
            store.opened(verdict.host)
            openOutside(url)
            return .handled
        case .app:
            openOutside(url)
            return .handled
        case .ask:
            asking = Asking(url: url, verdict: verdict)
            return .handled
        case .block:
            return .discarded
        }
    }

    /// What a link shows when it is written `[text](url)`; nil for a bare URL.
    static func shownText(of url: URL, in markdown: String) -> String? {
        let pattern = /\[([^\]]+)\]\(([^)\s]+)\)/
        for match in markdown.matches(of: pattern) where URL(string: String(match.2))?.absoluteString == url.absoluteString {
            return String(match.1)
        }
        return nil
    }
}
