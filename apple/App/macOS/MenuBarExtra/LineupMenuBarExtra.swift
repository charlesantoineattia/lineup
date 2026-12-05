import HubDesign
import SwiftUI

/// The menu bar extra (DESIGN §11.5): the icon with the dev band's tone and a running timer's
/// countdown, the popover, quick add, ⌥-click to open the app and ⌃⌥Space to toggle it.
/// `LineupApp` (A7) adds this scene with `init(model:)`.
struct LineupMenuBarExtra: Scene {
    let model: AppModel
    @State private var controller: MenuBarController
    /// Réglages (A22) can offer to hide it.
    @AppStorage("MenuBarExtraShown") private var isShown = true

    init(model: AppModel) {
        self.model = model
        _controller = State(initialValue: MenuBarController(model: model))
    }

    var body: some Scene {
        MenuBarExtra(isInserted: $isShown) {
            MenuBarPopover(controller: controller)
                .lineupEnvironment(model)
                .tint(Color.hub.tint)
        } label: {
            MenuBarLabel(controller: controller)
        }
        .menuBarExtraStyle(.window)
    }
}

/// Lives from launch, popover open or not, so it hands the scene's `openWindow` to the
/// controller: AppKit cannot bring a closed SwiftUI window back.
struct MenuBarLabel: View {
    let controller: MenuBarController
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let signal = controller.signal
        HStack(spacing: 3) {
            Image(nsImage: MenuBarIcon.image(for: signal))
            if let countdown = signal.countdown {
                Text(countdown).monospacedDigit()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(signal.accessibilityLabel)
        .task { controller.start(openWindow: openWindow) }
    }
}
