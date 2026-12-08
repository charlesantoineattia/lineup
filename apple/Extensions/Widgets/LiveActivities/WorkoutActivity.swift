#if os(iOS)
    import ActivityKit
    import HubCore
    import HubDesign
    import HubIntents
    import SwiftUI
    import WidgetKit

    /// The workout Live Activity and its Dynamic Island (DESIGN §11.2). The widget bundle of A19
    /// lists it on iOS. The views are `HubIntents`' so the Mac snapshots draw the same ones.
    struct WorkoutActivity: Widget {
        var body: some WidgetConfiguration {
            ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
                WorkoutActivityView(attributes: context.attributes, state: context.state, isStale: context.isStale)
                    .environment(\.locale, HubLanguage.locale)
                    .activitySystemActionForegroundColor(Color.hub.tint)
                    .widgetURL(context.attributes.url)
            } dynamicIsland: { context in
                DynamicIsland {
                    DynamicIslandExpandedRegion(.leading) {
                        WorkoutIslandExpanded.Leading(state: context.state)
                    }
                    DynamicIslandExpandedRegion(.trailing) {
                        WorkoutIslandExpanded.Trailing(state: context.state)
                    }
                    DynamicIslandExpandedRegion(.center) {
                        WorkoutIslandExpanded.Center(attributes: context.attributes, state: context.state, isStale: context.isStale)
                    }
                    DynamicIslandExpandedRegion(.bottom) {
                        WorkoutIslandExpanded.Bottom(state: context.state, isStale: context.isStale)
                    }
                } compactLeading: {
                    WorkoutIslandRing(state: context.state)
                } compactTrailing: {
                    WorkoutIslandClock(state: context.state)
                } minimal: {
                    WorkoutIslandRing(state: context.state)
                }
                .widgetURL(context.attributes.url)
                .keylineTint(context.state.isFinished ? Color.hub.color(.phaseWorkStart) : nil)
            }
        }
    }
#endif
