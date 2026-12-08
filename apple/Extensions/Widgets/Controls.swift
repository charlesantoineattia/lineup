import AppIntents
import HubIntents
import SwiftUI
import WidgetKit

// The controls of DESIGN §11.3, for Control Center, the Action button and the Lock Screen.
// Each opens the app where the action happens.

struct MealPhotoControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: HubIntents.Control.mealPhoto) {
            ControlWidgetButton(action: MealPhotoIntent()) {
                Label(WidgetCopy.string("widgets.control.meal_photo"), systemImage: "camera.fill")
            }
        }
        .displayName(LocalizedStringResource("Photo du repas"))
        .description(LocalizedStringResource("Ouvre l'appareil photo du journal alimentaire."))
    }
}

struct NewReminderControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: HubIntents.Control.newReminder) {
            ControlWidgetButton(action: OpenNewReminderIntent()) {
                Label(WidgetCopy.string("widgets.control.new_reminder"), systemImage: "bell.badge")
            }
        }
        .displayName(LocalizedStringResource("Nouveau rappel"))
        .description(LocalizedStringResource("Ouvre le formulaire de rappel."))
    }
}

struct ResumeWorkoutControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: HubIntents.Control.resumeWorkout) {
            ControlWidgetButton(action: ResumeWorkoutIntent()) {
                Label(WidgetCopy.string("widgets.control.resume_workout"), systemImage: "figure.run")
            }
        }
        .displayName(LocalizedStringResource("Reprendre la séance"))
        .description(LocalizedStringResource("Reprend la séance en cours, ou démarre la suivante."))
    }
}

/// "Parler à <name>": the chat, a voice message already recording.
struct TalkControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: HubIntents.Control.talk) {
            ControlWidgetButton(action: TalkToAssistantIntent()) {
                Label(WidgetCopy.string("widgets.control.talk \(AssistantName.saved)"), systemImage: "waveform")
            }
        }
        .displayName(LocalizedStringResource("Parler à l’assistant"))
        .description(LocalizedStringResource("Ouvre la discussion, micro ouvert."))
    }
}

struct TimerControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: HubIntents.Control.timer) {
            ControlWidgetButton(action: StartTimerIntent(minutes: 5)) {
                Label(WidgetCopy.string("widgets.control.timer"), systemImage: "timer")
            }
        }
        .displayName(LocalizedStringResource("Minuteur 5 min"))
        .description(LocalizedStringResource("Lance un minuteur de cinq minutes."))
    }
}
