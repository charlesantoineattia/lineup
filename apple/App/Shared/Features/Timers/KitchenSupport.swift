import Foundation
import HubDesign
import HubStore
import SwiftUI

/// `-HubDemo <name>` in mock mode: starts a kitchen screen on a prepared state, for screenshots
/// and UI tests, until the shell's `-HubRoute` can reach covers and sheets. Ignored outside
/// mock mode. Names: `timers` (Minuteurs with fixture timers), `new-timer`, `nowbar`,
/// `nowbar-timers` and `nowbar-cooking` (iPhone, with `-HubFeature timers`), `guides`,
/// `overview`, `guide-overview`, `stepper`, `stepper-last`, `checklist`, and `sheet-timers` and
/// `cover-stepper` (with `-HubFeature recipes`: Minuteurs and the stepper presented for real).
enum KitchenDemo {
    static func value(_ model: AppModel) -> String? {
        guard model.mode.isMock else { return nil }
        return UserDefaults.standard.string(forKey: "HubDemo")
    }

    static let recipeID = "poulet-riz-brocoli"
    static let guideID = "detartrer-la-machine-a-cafe"
}

extension View {
    /// Hands the app's audio, speech, haptics and toasts to the timer engine, so a timer that
    /// ends rings and toasts wherever the app is. `AppModel` does it once at launch; the kitchen
    /// screens and the Now bar repeat it so the engine is never left on its silent stand-ins.
    func kitchenConnection() -> some View {
        modifier(KitchenConnection())
    }

    /// The label colour of a `.borderedProminent` kitchen button tinted `domain.recipes`.
    func kitchenProminentLabel() -> some View {
        modifier(KitchenProminentLabel())
    }
}

/// Contrasting ink on the tinted fill; the system's own ink on a Mac window in the
/// background, where the fill turns grey and a fixed white or black would not read.
private struct KitchenProminentLabel: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    #if os(macOS)
    @Environment(\.controlActiveState) private var controlActiveState
    #endif

    func body(content: Content) -> some View {
        content.foregroundStyle(ink)
    }

    private var ink: Color {
        #if os(macOS)
        if controlActiveState == .inactive { return .primary }
        #endif
        return colorScheme == .dark ? .black : .white
    }
}

private struct KitchenConnection: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content
            .environment(\.hubImageLoader, imageLoader)
            .task {
                model.timers.connect(audio: model.audio, speech: model.speech, haptics: model.haptics, toasts: model.toasts)
            }
    }

    @Environment(\.hubImageLoader) private var inherited

    private var imageLoader: HubImageLoader {
        if let inherited { return inherited }
        let images = model.images
        return HubImageLoader { name in try await images.data(for: name, kind: .guide) }
    }
}
