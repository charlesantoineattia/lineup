import AppIntents
import HubDesign
import HubIntents
import SwiftUI

/// How to talk to the assistant with Siri, said plainly: the phrases that work out of the box
/// ("Dis Siri, demande à Lineup"), then how to say the assistant's own name. Apple lets an
/// app's phrases name only the app (or a synonym fixed in the build, `LINEUP_ASSISTANT_NAME`),
/// so for any other name the user makes a personal shortcut named after it; no app can create
/// one for them, and this sheet does not pretend to.
struct SiriGuideSheet: View {
    @Environment(HubCapabilities.self) private var capabilities
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    private var name: String { capabilities.assistantName }

    /// The build already answers to the name (`INAlternativeAppNames`).
    private var buildKnowsName: Bool {
        let synonyms = Bundle.main.object(forInfoDictionaryKey: "INAlternativeAppNames") as? [[String: Any]] ?? []
        return synonyms.contains { ($0["INAlternativeAppName"] as? String)?.caseInsensitiveCompare(name) == .orderedSame }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(ChatCopy.text("chat.siri.say \(appName)"))
                    Text(ChatCopy.string("chat.siri.then"))
                        .foregroundStyle(.secondary)
                    #if os(iOS)
                        SiriTipView(intent: AskAssistantIntent())
                    #endif
                } header: {
                    Text(ChatCopy.string("chat.siri.ready"))
                }

                Section {
                    if buildKnowsName {
                        Text(ChatCopy.text("chat.siri.synonym \(name)"))
                    } else {
                        step(1, ChatCopy.string("chat.siri.step.open"))
                        step(2, ChatCopy.string("chat.siri.step.add"))
                        step(3, ChatCopy.text("chat.siri.step.name \(name)"))
                        step(4, ChatCopy.text("chat.siri.step.say \(name)"))
                        openShortcuts
                    }
                } header: {
                    Text(ChatCopy.text("chat.siri.name \(name)"))
                } footer: {
                    Text(ChatCopy.string("chat.siri.footer"))
                }
            }
            .formStyle(.grouped)
            .navigationTitle(ChatCopy.text("chat.siri.title \(name)"))
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(CommonCopy.done) { dismiss() }
                }
            }
        }
        #if os(macOS)
            .frame(minWidth: 460, idealWidth: 520, minHeight: 480)
        #endif
    }

    private var appName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Lineup"
    }

    private func step(_ number: Int, _ text: String) -> some View {
        Label {
            Text(text)
        } icon: {
            Text("\(number)")
                .font(.footnote.weight(.bold))
                .foregroundStyle(Color.hub.onTint)
                .frame(width: 22, height: 22)
                .background(Color.hub.tint, in: Circle())
        }
    }

    @ViewBuilder private var openShortcuts: some View {
        #if os(iOS)
            ShortcutsLink()
                .shortcutsLinkStyle(.automaticOutline)
                .frame(maxWidth: .infinity)
        #else
            Button(ChatCopy.string("chat.siri.open")) {
                if let url = URL(string: "shortcuts://") { openURL(url) }
            }
        #endif
    }
}
