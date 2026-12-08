#if os(iOS)
    import ActivityKit
    import HubCore
    import HubDesign
    import HubIntents
    import SwiftUI
    import WidgetKit

    /// The one Live Activity for every kitchen timer (DESIGN §11.2). The widget bundle of A19
    /// lists it on iOS. The views are `HubIntents`' so the Mac snapshots draw the same ones.
    struct TimersActivity: Widget {
        var body: some WidgetConfiguration {
            ActivityConfiguration(for: TimersActivityAttributes.self) { context in
                let state = context.state.shown(isStale: context.isStale)
                TimersActivityView(state: state)
                    .environment(\.locale, HubLanguage.locale)
                    .activityBackgroundTint(state.backgroundTint)
                    .activitySystemActionForegroundColor(state.isRinging ? Color.hub.timerAlarm : Color.hub.tint)
                    .widgetURL(TimersActivityAttributes.url)
            } dynamicIsland: { context in
                let state = context.state.shown(isStale: context.isStale)
                return DynamicIsland {
                    DynamicIslandExpandedRegion(.leading) {
                        TimersIslandExpanded.Leading(state: state)
                    }
                    DynamicIslandExpandedRegion(.trailing) {
                        TimersIslandExpanded.Trailing(state: state)
                    }
                    DynamicIslandExpandedRegion(.center) {
                        TimersIslandExpanded.Center(state: state)
                    }
                    DynamicIslandExpandedRegion(.bottom) {
                        TimersIslandExpanded.Bottom(state: state)
                    }
                } compactLeading: {
                    TimersIslandRing(state: state)
                } compactTrailing: {
                    TimersIslandClock(state: state)
                } minimal: {
                    TimersIslandRing(state: state)
                }
                .widgetURL(TimersActivityAttributes.url)
                .keylineTint(state.isRinging ? Color.hub.timerAlarm : nil)
            }
        }
    }
#endif
