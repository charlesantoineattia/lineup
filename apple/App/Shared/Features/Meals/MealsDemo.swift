import Foundation
import HubAPI
import HubCore

/// What `-MealsDemo offline-cached|add-offline` needs in mock mode to reach the offline states
/// of the day from the command line (ARCHITECTURE §9.5).
@MainActor
enum MealsDemo {
    /// Cuts the mock's network, then reads the day again: the cached day shows under the banner.
    static func goOffline(_ model: AppModel, reload: () async -> Void) async {
        guard let mock = model.repository.client as? MockHubClient else { return }
        await mock.setOffline(true)
        await reload()
    }

    /// A meal noted while the network is down, so its card says "En attente d'envoi".
    static func offlineMeal(on day: LocalDay) -> MealIn {
        MealIn(
            date: day, time: LocalTime(hour: 16, minute: 30), moment: .snack,
            text: MealsCopy.string("meals.demo.offline_text"), photo: .empty)
    }
}
