import AppIntents
import Foundation
import HubAPI
import HubCore
import HubStore
import WidgetKit

/// "Marquer un rappel comme fait" (DESIGN §11.4) from Siri and Shortcuts. The reminder leaves
/// the widgets at once; offline, the write waits in `PendingWrites`.
public struct CompleteReminderIntent: AppIntent {
    public static let title: LocalizedStringResource = "Marquer un rappel comme fait"
    public static let description = IntentDescription("Coche un rappel dans Lineup. Un rappel qui se répète est fait pour aujourd'hui.")
    public static let supportedModes: IntentModes = .background
    public static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Rappel")
    public var reminder: ReminderEntity

    public init() {}

    public static var parameterSummary: some ParameterSummary {
        Summary("Marquer \(\.$reminder) comme fait")
    }

    public func perform() async throws -> some IntentResult & ProvidesDialog {
        try await ReminderCompletion.complete(id: reminder.id, title: reminder.title)
        return .result(dialog: "C'est noté : « \(reminder.title) ».")
    }
}

/// The interactive "Fait" of the widgets. It takes the id as plain text, so a tap does not
/// first look the reminder up on the hub as an entity parameter would.
public struct CompleteReminderButtonIntent: AppIntent {
    public static let title: LocalizedStringResource = "Rappel fait"
    public static let isDiscoverable = false
    public static let supportedModes: IntentModes = .background
    public static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Identifiant")
    public var reminderID: String

    @Parameter(title: "Titre")
    public var reminderTitle: String

    public init() {}

    public init(reminderID: String, title: String) {
        self.reminderID = reminderID
        reminderTitle = title
    }

    public func perform() async throws -> some IntentResult {
        try await ReminderCompletion.complete(id: reminderID, title: reminderTitle)
        return .result()
    }
}

enum ReminderCompletion {
    /// Hides the reminder and redraws the widgets first, then writes, then refreshes the
    /// cached snapshots and redraws again.
    static func complete(id: String, title: String, runtime: IntentRuntime = .current()) async throws {
        guard runtime.isConnected else { throw IntentFailure.unpaired }
        try runtime.require(.reminders)
        CompletedReminders.insert(id, at: Date())
        WidgetCenter.shared.reloadAllTimelines()
        let delivery: PendingWrites.Delivery<ReminderResponse>
        do {
            delivery = try await runtime.write(
                Routes.Reminders.done(id), label: WidgetCopy.string("widgets.outbox.reminder_done \(title)"), completesReminder: id)
        } catch {
            CompletedReminders.remove(id)
            WidgetCenter.shared.reloadAllTimelines()
            throw IntentFailure.unavailable
        }
        if case .sent = delivery {
            await WidgetRefresh.afterReminderChange(runtime)
        }
    }
}

/// "Nouveau rappel" from Siri and Shortcuts: written straight to the hub, in the space asked
/// for, else the one the Focus shows, else the scope the app was last left in.
public struct NewReminderIntent: AppIntent {
    public static let title: LocalizedStringResource = "Nouveau rappel"
    public static let description = IntentDescription("Ajoute un rappel dans Lineup, pour aujourd'hui ou à la date choisie.")
    public static let supportedModes: IntentModes = .background
    public static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Rappel", requestValueDialog: "De quoi dois-je te rappeler ?")
    public var text: String

    @Parameter(title: "Quand", description: "Sans date, le rappel est pour aujourd'hui.")
    public var date: Date?

    @Parameter(title: "Espace")
    public var space: SpaceOption?

    public init() {}

    public static var parameterSummary: some ParameterSummary {
        Summary("Me rappeler \(\.$text) \(\.$date)") {
            \.$space
        }
    }

    public func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<ReminderEntity> {
        let runtime = IntentRuntime.current()
        guard runtime.isConnected else { throw IntentFailure.unpaired }
        try runtime.require(.reminders)
        let title = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw $text.needsValueError("De quoi dois-je te rappeler ?") }
        let scope = await runtime.shownScope()
        let chosen: Space = space.flatMap(\.scope.space) ?? scope.space ?? .perso
        let at = date ?? runtime.now
        let day = LocalDay(at, in: .current)
        let moment = date == nil ? LocalMoment(day: day) : LocalMoment(day: day, time: LocalTime(at, in: .current))
        let form = ReminderForm(title: title, on: moment.description, space: chosen)
        let entity: ReminderEntity
        do {
            switch try await runtime.write(Routes.Reminders.create(form, idempotencyKey: UUID().uuidString.lowercased()), label: WidgetCopy.string("widgets.outbox.reminder_new \(title)")) {
            case .sent(let response):
                entity = ReminderEntity(response.reminder, now: runtime.now)
                await WidgetRefresh.afterReminderChange(runtime)
            case .pending(let entry):
                entity = ReminderEntity(pending: entry.id, title: title, space: chosen)
            }
        } catch {
            throw IntentFailure.unavailable
        }
        let when = date.map { WidgetCopy.when($0, now: runtime.now) } ?? WidgetCopy.string("widgets.when.today_plain")
        if entity.isPending {
            return .result(value: entity, dialog: "Pas de réseau : « \(title) » sera ajouté dès que possible, \(when).")
        }
        return .result(value: entity, dialog: "Rappel ajouté : « \(title) », \(when).")
    }
}

/// The control "Nouveau rappel": opens the reminder form in the app.
public struct OpenNewReminderIntent: AppIntent {
    public static let title: LocalizedStringResource = "Écrire un rappel"
    public static let description = IntentDescription("Ouvre le formulaire de rappel de Lineup.")
    public static let isDiscoverable = false
    public static let supportedModes: IntentModes = .foreground(.immediate)

    public init() {}

    public func perform() async throws -> some IntentResult {
        let scope = await IntentRuntime.current().shownScope()
        return PendingLink.open(HubLinks.newReminder(space: scope.space))
    }
}

/// Spotlight and Shortcuts open a reminder on its detail.
public struct OpenReminderIntent: OpenIntent {
    public static let title: LocalizedStringResource = "Ouvrir un rappel"
    public static let isDiscoverable = false
    public static let supportedModes: IntentModes = .foreground(.immediate)

    @Parameter(title: "Rappel")
    public var target: ReminderEntity

    public init() {}

    public func perform() async throws -> some IntentResult {
        PendingLink.open(HubLinks.reminder(target.id))
    }
}

/// Keeps the cached snapshots and the widgets in step after a write from outside the app.
enum WidgetRefresh {
    static func afterReminderChange(_ runtime: IntentRuntime) async {
        async let reminders = runtime.freshest(.reminders, Routes.Reminders.list(), budget: .seconds(3))
        async let all = runtime.freshest(.overview(.all), Routes.overview(space: .all), budget: .seconds(3))
        async let pro = runtime.freshest(.overview(.pro), Routes.overview(space: .pro), budget: .seconds(3))
        async let perso = runtime.freshest(.overview(.perso), Routes.overview(space: .perso), budget: .seconds(3))
        _ = await (reminders, all, pro, perso)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
