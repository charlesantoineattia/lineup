import SwiftUI

/// Aujourd'hui (DESIGN §5): the sentence and the inbox, or one section in full ("Tout voir").
struct TodayRootView: View {
    let route: TodayRoute

    var body: some View {
        switch route {
        case .inbox: TodayScreen()
        case .section(let section): TodaySectionScreen(section: section)
        }
    }
}

#Preview("Aujourd'hui") {
    TodayRootView(route: .inbox)
        .previewEnvironment()
}

#Preview("Aujourd'hui, sombre") {
    TodayRootView(route: .inbox)
        .previewEnvironment()
        .preferredColorScheme(.dark)
}

#Preview("À traiter") {
    NavigationStack { TodayRootView(route: .section(.attention)) }
        .previewEnvironment()
}

#Preview("À traiter, sombre") {
    NavigationStack { TodayRootView(route: .section(.attention)) }
        .previewEnvironment()
        .preferredColorScheme(.dark)
}
