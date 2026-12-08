import AppIntents
import HubIntents

/// The App Shortcuts of DESIGN §11.4, ready in Siri, Spotlight and Shortcuts without any setup.
/// They must live in the app target; the intents themselves are in `HubIntents`.
struct LineupShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: WhatsWaitingIntent(),
            phrases: [
                "Qu'est-ce qui m'attend dans \(.applicationName)",
                "Qu'est-ce qui m'attend avec \(.applicationName)",
                "Quoi de neuf dans \(.applicationName)",
            ],
            shortTitle: "Ce qui m'attend",
            systemImageName: "tray.full")
        // Siri asks what to say: a phrase cannot carry free text. The phrases are translated in
        // AppShortcuts.xcstrings; the app's name has a synonym when the build sets
        // LINEUP_ASSISTANT_NAME ("Dis Siri, demande à <name>").
        AppShortcut(
            intent: AskAssistantIntent(),
            phrases: [
                "Demande à \(.applicationName)",
                "Dis à \(.applicationName)",
                "Message pour \(.applicationName)",
                "Demander à \(.applicationName)",
                "Écrire à l'assistant dans \(.applicationName)",
            ],
            shortTitle: "Message à l’assistant",
            systemImageName: "bubble.left.and.text.bubble.right")
        AppShortcut(
            intent: MealPhotoIntent(),
            phrases: ["Photo du repas avec \(.applicationName)", "Prendre mon repas en photo avec \(.applicationName)"],
            shortTitle: "Photo du repas",
            systemImageName: "camera.fill")
        AppShortcut(
            intent: LogMealIntent(),
            phrases: ["Noter un repas dans \(.applicationName)"],
            shortTitle: "Noter un repas",
            systemImageName: "fork.knife")
        AppShortcut(
            intent: NewReminderIntent(),
            phrases: ["Nouveau rappel dans \(.applicationName)", "Ajoute un rappel dans \(.applicationName)"],
            shortTitle: "Nouveau rappel",
            systemImageName: "bell.badge")
        AppShortcut(
            intent: CompleteReminderIntent(),
            phrases: [
                "Marquer \(\.$reminder) comme fait dans \(.applicationName)",
                "Marquer un rappel comme fait dans \(.applicationName)",
            ],
            shortTitle: "Rappel fait",
            systemImageName: "checkmark.circle")
        AppShortcut(
            intent: StartWorkoutIntent(),
            phrases: [
                "Démarrer la séance \(\.$programme) dans \(.applicationName)",
                "Démarrer la séance avec \(.applicationName)",
            ],
            shortTitle: "Démarrer la séance",
            systemImageName: "figure.run")
        AppShortcut(
            intent: StartTimerIntent(),
            phrases: ["Lancer un minuteur dans \(.applicationName)", "Minuteur \(.applicationName)"],
            shortTitle: "Minuteur",
            systemImageName: "timer")
        AppShortcut(
            intent: OpenPullRequestIntent(),
            phrases: ["Ouvrir la PR \(\.$target) dans \(.applicationName)", "Ouvrir une PR dans \(.applicationName)"],
            shortTitle: "Ouvrir la PR",
            systemImageName: "arrow.triangle.pull")
        AppShortcut(
            intent: SearchSessionsIntent(),
            phrases: ["Chercher dans mes sessions \(.applicationName)", "Chercher dans mes sessions avec \(.applicationName)"],
            shortTitle: "Chercher dans les sessions",
            systemImageName: "text.magnifyingglass")
    }

    static let shortcutTileColor: ShortcutTileColor = .purple
}

/// Brings the intents and entities of the `HubIntents` package into the app's metadata.
struct LineupAppIntents: AppIntentsPackage {
    static var includedPackages: [any AppIntentsPackage.Type] { [HubIntentsPackage.self] }
}
