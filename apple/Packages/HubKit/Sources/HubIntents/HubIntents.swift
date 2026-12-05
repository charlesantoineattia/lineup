import AppIntents

/// App Intents and entities shared by the app, the widgets and the controls (ARCHITECTURE §2),
/// registered with the app and the widget extension through `HubIntentsPackage`. A20 owns
/// `LiveActivities/`, A18 owns `Notifications/`.
public enum HubIntents {
    /// The widget kinds, shared by the extension's configurations and `WidgetCenter` reloads.
    public enum Kind {
        public static let attention = "lineup.attention"
        public static let reminders = "lineup.reminders"
        public static let meals = "lineup.meals"
        public static let workout = "lineup.workout"
    }

    /// The control kinds of DESIGN §11.3.
    public enum Control {
        public static let mealPhoto = "lineup.control.meal-photo"
        public static let newReminder = "lineup.control.new-reminder"
        public static let resumeWorkout = "lineup.control.resume-workout"
        public static let timer = "lineup.control.timer"
    }
}

/// Lets the app and the widget extension see the intents and entities of this library.
public struct HubIntentsPackage: AppIntentsPackage {}
