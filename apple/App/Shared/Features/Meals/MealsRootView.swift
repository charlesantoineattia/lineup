import HubCore
import HubDesign
import HubStore
import SwiftUI

/// Journal alimentaire: day, meal sheet, estimate correction, photo viewer (DESIGN §7.10).
struct MealsRootView: View {
    let route: MealsRoute
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router

    var body: some View {
        content
            .environment(\.hubImageLoader, HubImageLoader { [images = model.images] name in
                try await images.data(for: name, kind: .mealPhoto)
            })
    }

    @ViewBuilder private var content: some View {
        switch route {
        case .day(let day):
            MealsDayScreen(initialDay: day)
        case .new(let day, let capture):
            MealSheet(mode: .new(day: day ?? MealsClock.today(mode: model.mode), capture: capture))
        case .edit(let id):
            MealLookup(id: id) { MealSheet(mode: .edit($0)) }
        case .correctEstimate(let id):
            MealLookup(id: id) { EstimateCorrectionSheet(meal: $0) }
        case .photo(let name):
            PhotoViewer(name: name) { router.dismiss() }
        }
    }
}

/// A sheet about one meal of a loaded day; a meal that is gone says so.
private struct MealLookup<Content: View>: View {
    let id: String
    @ViewBuilder let content: (Meal) -> Content
    @Environment(MealsStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let meal = store.meal(id: id) {
            content(meal)
        } else {
            EmptyState(ErrorCopy.message(for: .notFound), symbol: "questionmark.folder", placement: .center)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button { dismiss() } label: { Label(CommonCopy.close, systemImage: "xmark") }
                    }
                }
        }
    }
}

#Preview("Day") {
    NavigationStack { MealsRootView(route: .day(nil)) }
        .previewEnvironment()
}

#Preview("Day, dark") {
    NavigationStack { MealsRootView(route: .day(nil)) }
        .previewEnvironment()
        .preferredColorScheme(.dark)
}

#Preview("New meal") {
    NavigationStack { MealsRootView(route: .new(day: nil, capture: .text)) }
        .previewEnvironment()
}
