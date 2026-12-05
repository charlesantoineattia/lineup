import AppKit
import SwiftUI

/// The keys that mean one thing on a row and another in a text field (DESIGN §3.4): ⌘C copies
/// the focused row's link unless text is being edited or selected, and ⌘⌫ deletes the row
/// unless a field is being edited, where it deletes to the start of the line. A menu key
/// equivalent alone would take them from the field. While the palette is shown, its handler
/// sees every key first: a local monitor runs before the menus' key equivalents.
@MainActor
final class CommandKeyMonitor {
    /// The palette's keys while it is shown, for the window that shows it (any window when
    /// `window` is `nil`).
    struct PaletteKeys {
        weak var window: NSWindow?
        let handle: @MainActor (NSEvent) -> Bool
    }

    static let shared = CommandKeyMonitor()

    var palette: PaletteKeys?
    private var monitor: Any?
    private var actions: ItemActions?

    func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            nonisolated(unsafe) let event = event
            let used = MainActor.assumeIsolated { CommandKeyMonitor.shared.handle(event) }
            return used ? nil : event
        }
    }

    func update(_ actions: ItemActions?) {
        self.actions = actions
    }

    /// `true` when the event was used.
    func handle(_ event: NSEvent) -> Bool {
        if let palette, palette.window == nil || event.window == nil || palette.window === event.window, palette.handle(event) {
            return true
        }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function])
        guard flags == .command else { return false }
        let editing = isEditingText(in: event.window)
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "c":
            guard !editing, let copy = actions?.copyLink else { return false }
            copy()
            return true
        case "\u{7F}":
            guard editing else { return false }
            event.window?.firstResponder?.doCommand(by: #selector(NSStandardKeyBindingResponding.deleteToBeginningOfLine(_:)))
            return true
        default:
            return false
        }
    }

    private func isEditingText(in window: NSWindow?) -> Bool {
        guard let responder = window?.firstResponder else { return false }
        if let text = responder as? NSTextView {
            return text.isEditable || text.selectedRange().length > 0
        }
        return responder is NSTextField
    }
}
