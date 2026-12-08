import HubCore
import HubDesign
import SwiftUI

/// One note in the list (DESIGN §4.1, §6.6): its state, title, where it comes from and runs,
/// its age, and the outbox mark while a write waits.
struct HandoffRow: View {
    let handoff: Handoff
    let density: RowDensity
    let showsSpace: Bool
    let isPending: Bool
    /// False under a repo's group label, which already names it.
    var showsRepo = true
    /// Space on the Mac unfolds the row to the note's first lines (DESIGN §3.4); nil on the iPhone.
    var peeked: Binding<Bool>?

    var body: some View {
        ItemRow<HandoffPeek>(
            handoff.title,
            titleLanguage: Self.language(of: handoff.title),
            leading: .status(handoff.itemStatus),
            context: context,
            trailing: handoff.dateValue.map { .age($0) } ?? .none,
            space: showsSpace ? SpaceKind(rawValue: handoff.space.rawValue) : nil,
            isDimmed: handoff.state == .canceled,
            density: density,
            detail: isPending ? CommonCopy.pendingSend : nil,
            unfolded: handoff.peekText == nil ? nil : peeked
        ) {
            HandoffPeek(text: handoff.peekText ?? "")
        }
    }

    private var context: [ItemRow<HandoffPeek>.Part] {
        handoff.contextParts(showsRepo: showsRepo)
    }

    /// Notes are written in English or French whatever the app's language: VoiceOver reads a
    /// title in the other one with that language's voice.
    static func language(of text: String) -> Locale.Language? {
        let french = ["é", "è", "à", "ç", "ê", " le ", " la ", " les ", " des ", " du ", " de ", " un ", " une "]
        let lowered = " \(text.lowercased()) "
        if french.contains(where: lowered.contains) {
            return HubLanguage.isFrench ? nil : Locale.Language(identifier: "fr")
        }
        let english = [" the ", " and ", " to ", " of ", " with ", " fix ", " write ", " continue ", " add ", " update "]
        guard english.contains(where: lowered.contains), HubLanguage.current != "en" else { return nil }
        return Locale.Language(identifier: "en")
    }
}

/// A row that opens its note: beside the list when `HandoffsPanes` splits, pushed otherwise.
struct HandoffLink<Label: View>: View {
    let id: String
    let label: Label
    @Environment(\.handoffsInPanes) private var inPanes

    init(id: String, @ViewBuilder label: () -> Label) {
        self.id = id
        self.label = label()
    }

    var body: some View {
        if inPanes {
            PaneLink(value: id) { label }
        } else {
            NavigationLink(value: Route.handoffs(.detail(id: id))) { label }
        }
    }
}

extension EnvironmentValues {
    /// Set by `HandoffsPanes`: rows select into the detail pane instead of pushing a route.
    @Entry var handoffsInPanes = false
}
