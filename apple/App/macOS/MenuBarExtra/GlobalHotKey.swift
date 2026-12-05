import AppKit
import Carbon.HIToolbox

/// ⌃⌥Space from any app by default (DESIGN §3.4): Carbon's hot keys need no Accessibility
/// permission and work in the sandbox. A refusal (the keys already taken) leaves
/// `isRegistered` false, and the popover then hides its hint.
@MainActor
final class GlobalHotKey {
    /// The keys, kept in the defaults so Réglages (A22) can change them.
    struct Shortcut: Equatable {
        static let defaultsKey = "MenuBarHotKey"
        static let standard = Shortcut(keyCode: kVK_Space, modifiers: controlKey | optionKey)

        var keyCode: Int
        var modifiers: Int

        /// `[keyCode, modifiers]` under `MenuBarHotKey`, Carbon's codes and flags.
        static func saved(in defaults: UserDefaults = .standard) -> Shortcut {
            guard let pair = defaults.array(forKey: defaultsKey) as? [Int], pair.count == 2 else { return .standard }
            return Shortcut(keyCode: pair[0], modifiers: pair[1])
        }

        func save(in defaults: UserDefaults = .standard) {
            defaults.set([keyCode, modifiers], forKey: Self.defaultsKey)
        }

        /// "⌃⌥Espace"; nil for a key this hint cannot name yet.
        var display: String? {
            guard keyCode == kVK_Space else { return nil }
            let glyphs = [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")]
                .filter { modifiers & $0.0 != 0 }
                .map(\.1)
                .joined()
            return glyphs + MenuBarCopy.string("menubar.hotkey.space")
        }
    }

    let shortcut: Shortcut
    private(set) var isRegistered = false
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: @MainActor () -> Void

    init(shortcut: Shortcut = .saved(), action: @escaping @MainActor () -> Void) {
        self.shortcut = shortcut
        self.action = action
        isRegistered = register()
    }

    isolated deinit {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
    }

    private func register() -> Bool {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let context = Unmanaged.passUnretained(self).toOpaque()
        let installed = InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            guard let context else { return OSStatus(eventNotHandledErr) }
            let hotKey = Unmanaged<GlobalHotKey>.fromOpaque(context).takeUnretainedValue()
            // Carbon delivers application events on the main thread.
            MainActor.assumeIsolated { hotKey.action() }
            return noErr
        }, 1, &spec, context, &handler)
        guard installed == noErr else { return false }
        let id = EventHotKeyID(signature: OSType(0x4C4E_5550), id: 1)
        let status = RegisterEventHotKey(
            UInt32(shortcut.keyCode), UInt32(shortcut.modifiers), id, GetApplicationEventTarget(), 0, &hotKey
        )
        return status == noErr
    }
}

/// The status item SwiftUI's `MenuBarExtra` made: SwiftUI has no call to open its window, so
/// the hot key clicks its button, and ⌥-click is caught before the window opens.
@MainActor
enum StatusItemButton {
    static func toggle() {
        guard let button = find() else { return }
        NSApp.activate()
        button.performClick(nil)
    }

    static func isStatusItemWindow(_ window: NSWindow?) -> Bool {
        window.map { String(describing: type(of: $0)).contains("StatusBarWindow") } ?? false
    }

    private static func find() -> NSStatusBarButton? {
        for window in NSApp.windows where isStatusItemWindow(window) {
            if let button = window.contentView.flatMap(firstButton(in:)) { return button }
        }
        return nil
    }

    private static func firstButton(in view: NSView) -> NSStatusBarButton? {
        if let button = view as? NSStatusBarButton { return button }
        for subview in view.subviews {
            if let button = firstButton(in: subview) { return button }
        }
        return nil
    }
}
