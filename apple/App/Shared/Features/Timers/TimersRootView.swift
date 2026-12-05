import HubDesign
import SwiftUI

/// The Minuteurs sheet and free timers (DESIGN §7.8).
struct TimersRootView: View {
    let route: TimersRoute
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        content
            .kitchenConnection()
            .task {
                guard let demo = KitchenDemo.value(model), model.timers.board.isEmpty else { return }
                switch demo {
                case "timers", "nowbar": model.timers.seedDemo()
                case "nowbar-timers": model.timers.seedDemo(.timers)
                case "nowbar-cooking": model.timers.seedDemo(.cooking)
                default: break
                }
            }
    }

    @ViewBuilder private var content: some View {
        switch KitchenDemo.value(model) {
        case "new-timer":
            NewTimerView(isRoot: true)
        #if os(iOS)
        case "nowbar", "nowbar-timers", "nowbar-cooking":
            NowBarDemoHarness()
        #endif
        default:
            switch route {
            case .board:
                TimersBoardView()
                    #if os(iOS)
                    // At accessibility sizes the quick starts do not fit the medium detent.
                    .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
                    // Opaque: the screen behind must not show through the empty board.
                    .presentationBackground(Color.hubGroupedBackground)
                    #endif
            case .new:
                NewTimerView(isRoot: true)
            }
        }
    }
}

#Preview {
    NavigationStack { TimersRootView(route: .board) }
        .previewEnvironment()
}
