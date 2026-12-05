import SwiftUI

/// What the focused list row or detail can do, published by each feature with
/// `.focusedSceneValue(\.itemActions, …)` and read by the menus and keys of A17 (DESIGN §3.4).
/// A `nil` action greys out its menu item.
struct ItemActions {
    var markDone: (@MainActor () -> Void)?
    var acknowledge: (@MainActor () -> Void)?
    var park: (@MainActor () -> Void)?
    var snooze: (@MainActor () -> Void)?
    var openInBrowser: (@MainActor () -> Void)?
    var copyLink: (@MainActor () -> Void)?
    var copyAsPrompt: (@MainActor () -> Void)?
    var delete: (@MainActor () -> Void)?
}

/// What the current section offers: ⌘N, ⌘F and ⌘R.
struct SectionActions {
    var newItem: (@MainActor () -> Void)?
    var find: (@MainActor () -> Void)?
    var refresh: (@MainActor () async -> Void)?
}

extension FocusedValues {
    @Entry var itemActions: ItemActions?
    @Entry var sectionActions: SectionActions?
}

extension View {
    /// Publishes a screen's actions to the Mac's menu bar (`LineupCommands`), their only
    /// reader. On iPhone it publishes nothing: two panes side by side each publishing a fresh
    /// value of the same key on every update made the scene re-render forever (the unfolded
    /// Duo froze opening a conversation beside Aujourd'hui).
    func menuBarActions<Value>(_ keyPath: WritableKeyPath<FocusedValues, Value?>, _ value: Value?) -> some View {
        #if os(macOS)
        focusedSceneValue(keyPath, value)
        #else
        self
        #endif
    }
}
