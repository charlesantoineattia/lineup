#if DEBUG
import HubAPI
import HubCore
import SwiftUI

extension AppModel {
    enum DevPreviewState {
        case standard
        case empty
        case offline
        case failing
        /// The server takes its time: the first load's skeletons.
        case slow
    }

    /// The fixtures moved to now, so ages read as they would live ("il y a 4 min"), for the Dev
    /// previews, store tests and Mac snapshots; or one of the states of DESIGN §10.
    static func devPreview(_ state: DevPreviewState = .standard) -> AppModel {
        let scenario: MockOptions.Scenario =
            switch state {
            case .standard, .slow: .standard
            case .empty: .empty
            case .offline: .offline
            case .failing: .failing
            }
        let latency: Duration = state == .slow ? .seconds(60) : .zero
        return .preview(MockOptions(scenario: scenario, latency: latency, clock: .live))
    }
}
#endif
