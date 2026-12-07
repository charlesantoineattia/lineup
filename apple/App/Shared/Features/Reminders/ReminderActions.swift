import HubAPI
import HubCore
import HubDesign
import Observation
import SwiftUI

/// The questions a reminder action may ask before it runs: "Arrêter ce rappel pour de bon ?"
/// and the date of "Choisir une date…". Held by the screen, so a fold keeps them (§19.5).
@Observable @MainActor
final class ReminderPrompts {
    var stopping: Reminder?
    var choosingDate: Reminder?
}

/// Every action of a reminder (DESIGN §4.3, §6.5), with its toast: the reversible ones wait 5 s
/// behind "Annuler" before they are sent, the others are sent at once.
@MainActor
struct ReminderActions {
    let store: RemindersStore
    let toasts: ToastCenter
    let router: Router
    let prompts: ReminderPrompts
    let reduceMotion: Bool
    var text = ReminderText()

    private var rowClear: Animation { HubMotion.adapted(HubMotion.rowClear, reduceMotion: reduceMotion) }
    private var spring: Animation { HubMotion.adapted(HubMotion.spring, reduceMotion: reduceMotion) }

    /// Tapping the checkbox, E, a full leading swipe: "Marquer comme fait" or "Fait pour
    /// aujourd'hui". The row leaves with "Rappel terminé · Annuler".
    func complete(_ reminder: Reminder) {
        staged(.done(stop: false), on: reminder, message: RemindersCopy.string("reminders.toast.done"), symbol: "checkmark")
    }

    func delete(_ reminder: Reminder) {
        staged(.delete, on: reminder, message: RemindersCopy.string("reminders.toast.deleted"), symbol: "trash")
    }

    /// "Demain", "Lundi prochain" or a chosen moment; the time of day is kept.
    func snooze(_ reminder: Reminder, to target: LocalMoment) {
        let message = RemindersCopy.string("reminders.toast.snoozed \(text.moment(target))")
        staged(.snooze(target.description), on: reminder, message: message, symbol: "calendar")
    }

    /// After "Arrêter ce rappel pour de bon ?": sent at once, restorable from Terminés.
    func stop(_ reminder: Reminder) {
        immediate(.done(stop: true), on: reminder, message: RemindersCopy.string("reminders.toast.stopped"), symbol: "stop.circle")
    }

    func restore(_ reminder: Reminder) {
        immediate(.restore, on: reminder, message: RemindersCopy.string("reminders.toast.restored"), symbol: "arrow.uturn.backward")
    }

    /// "Déplacer vers Pro / Perso": writes the `space:` key (DESIGN §2.1). The body is the cached
    /// reminder, so it carries its `rev`: a change made elsewhere since is never overwritten.
    func move(_ reminder: Reminder) {
        var form = ReminderForm(reminder)
        form.space = reminder.space.other
        let key = reminder.space.other == .pro ? "reminders.toast.moved.pro" : "reminders.toast.moved.perso"
        immediate(
            .update(form, rev: reminder.rev), on: reminder, message: RemindersCopy.string(String.LocalizationValue(key)),
            symbol: "arrow.left.arrow.right")
    }

    func edit(_ reminder: Reminder) {
        router.open(.reminders(.edit(id: reminder.id)))
    }

    func delegate(_ reminder: Reminder) {
        router.open(.dev(.delegate(HandoffDraftRequest.About(kind: .reminder, id: reminder.id), mode: .continue)))
    }

    func sendToAssistant(_ reminder: Reminder) {
        router.open(.reminders(.sendToAssistant(id: reminder.id)))
    }

    /// "En attente d'envoi": the write is in the outbox (DESIGN §10).
    static var pendingToast: ToastItem { ToastItem(CommonCopy.pendingSend, symbol: "arrow.triangle.2.circlepath") }

    func tomorrow(for reminder: Reminder) -> LocalMoment { text.tomorrow(keeping: reminder) }

    func nextMonday(for reminder: Reminder) -> LocalMoment { text.nextMonday(keeping: reminder) }

    // MARK: Sending

    private func staged(_ write: ReminderWrite, on reminder: Reminder, message: String, symbol: String) {
        let store = store
        let toasts = toasts
        let rowClear = rowClear
        let spring = spring
        withAnimation(rowClear) { store.stage(write, on: reminder) }
        toasts.show(ToastItem(
            message, symbol: symbol,
            action: { withAnimation(spring) { store.unstage(reminder.id) } },
            onExpire: { Task { await Self.send(write, on: reminder, store: store, toasts: toasts, animation: rowClear) } }))
    }

    private func immediate(_ write: ReminderWrite, on reminder: Reminder, message: String, symbol: String) {
        let store = store
        let toasts = toasts
        let rowClear = rowClear
        withAnimation(rowClear) { store.stage(write, on: reminder) }
        Task {
            switch await Self.send(write, on: reminder, store: store, toasts: toasts, animation: rowClear) {
            case .sent?: toasts.show(ToastItem(message, symbol: symbol))
            case .queued?, nil: break
            }
        }
    }

    /// Returns where the write went, or `nil` when it failed: "Échec de l'envoi · Réessayer"
    /// (DESIGN §10). A queued write says "En attente d'envoi" instead of its own toast.
    @discardableResult
    private static func send(
        _ write: ReminderWrite, on reminder: Reminder, store: RemindersStore, toasts: ToastCenter, animation: Animation
    ) async -> RemindersStore.Outcome? {
        do throws(APIError) {
            let outcome = try await store.commit(write, on: reminder)
            if case .queued = outcome { toasts.show(pendingToast) }
            return outcome
        } catch .changedElsewhere {
            // Retrying would send the same stale body: the list shows the latest version instead.
            toasts.show(ToastItem(ErrorCopy.message(for: .changedElsewhere), symbol: ErrorCopy.symbol(for: .changedElsewhere)))
            await store.refresh()
            return nil
        } catch {
            let message = [CommonCopy.sendFailed, RemindersErrors.message(error, lastSync: store.checkedAt)]
                .joined(separator: " · ")
            toasts.show(ToastItem(
                message, symbol: "exclamationmark.triangle.fill", symbolColor: .hub.statusAttention,
                actionTitle: CommonCopy.retry,
                action: {
                    withAnimation(animation) { store.stage(write, on: reminder) }
                    Task { await send(write, on: reminder, store: store, toasts: toasts, animation: animation) }
                }))
            return nil
        }
    }
}

// MARK: Menus and swipes

extension ReminderActions {
    /// What the row and the detail offer for this reminder, in the order of DESIGN §4.3.
    struct Offer {
        var complete = false
        var snooze = false
        var stop = false
        var restore = false
        var delete = false
        var edit = false
        var move = false
        var delegate = false
        var sendToAssistant = false

        var isEmpty: Bool { !(complete || snooze || stop || restore || delete || edit || move || delegate || sendToAssistant) }
    }

    func offer(for reminder: Reminder) -> Offer {
        guard !store.isReadOnly else { return Offer() }
        var offer = Offer()
        offer.delete = true
        // Created offline: the server has no such id yet, so the only action is to drop it.
        if RemindersStore.isLocal(reminder.id) { return offer }
        // A write already waits in the outbox: once it is replayed the cached `rev` is stale, so
        // an edit or a move sent now would be refused. The checkbox is disabled for the same reason.
        if store.queued.contains(reminder.id) {
            offer.delegate = reminder.state != .past
            offer.sendToAssistant = offer.delegate && HubCapabilities.offering(.requests)
            return offer
        }
        if reminder.state == .past {
            offer.restore = true
            return offer
        }
        // A repeating reminder already done today waits for its next time.
        offer.complete = !text.isDoneToday(reminder)
        offer.snooze = reminder.editable
        offer.stop = reminder.repeats
        offer.edit = reminder.editable
        offer.move = reminder.editable
        offer.delegate = true
        // A request in the chat, only while the hub serves it (hub-api.md §2.5).
        offer.sendToAssistant = HubCapabilities.offering(.requests)
        return offer
    }

    func completeTitle(_ reminder: Reminder, short: Bool = false) -> String {
        if reminder.repeats { return RemindersCopy.string("reminders.action.done_today") }
        return RemindersCopy.string(short ? "reminders.action.done.short" : "reminders.action.done")
    }

    func moveTitle(_ reminder: Reminder) -> String {
        RemindersCopy.string(reminder.space == .pro ? "reminders.action.move.perso" : "reminders.action.move.pro")
    }

    /// The three choices of "Reporter".
    @ViewBuilder
    func snoozeMenuItems(_ reminder: Reminder) -> some View {
        Button { snooze(reminder, to: tomorrow(for: reminder)) } label: {
            Label(RemindersCopy.string("reminders.action.snooze.tomorrow"), systemImage: "sunrise")
        }
        Button { snooze(reminder, to: nextMonday(for: reminder)) } label: {
            Label(RemindersCopy.string("reminders.action.snooze.next_monday"), systemImage: "calendar.badge.clock")
        }
        Button { prompts.choosingDate = reminder } label: {
            Label(RemindersCopy.string("reminders.action.snooze.pick"), systemImage: "calendar")
        }
    }

    /// Every action, for a context menu or the detail's "Plus" menu. The row's context menu
    /// shows the keys of DESIGN §3.4 as hints (`showsKeys`); E and ⌘⌫ themselves are handled by
    /// the list's key handler and A17's Élément menu, so the "Plus" menu declares none.
    @ViewBuilder
    func menuItems(_ reminder: Reminder, includeEdit: Bool = true, showsKeys: Bool = false) -> some View {
        let offer = offer(for: reminder)
        if offer.complete {
            Button { complete(reminder) } label: { Label(completeTitle(reminder), systemImage: "checkmark.circle") }
                .keyboardShortcut(showsKeys ? KeyboardShortcut("e", modifiers: []) : nil)
        }
        if offer.restore {
            Button { restore(reminder) } label: {
                Label(RemindersCopy.string("reminders.action.restore"), systemImage: "arrow.uturn.backward.circle")
            }
        }
        if offer.snooze {
            Menu {
                snoozeMenuItems(reminder)
            } label: {
                Label(RemindersCopy.string("reminders.action.snooze"), systemImage: "clock.arrow.circlepath")
            }
        }
        if includeEdit, offer.edit {
            Button { edit(reminder) } label: { Label(RemindersCopy.string("reminders.action.edit"), systemImage: "pencil") }
        }
        if offer.delegate {
            Button { delegate(reminder) } label: {
                Label(RemindersCopy.string("reminders.action.delegate"), systemImage: "sparkles")
            }
        }
        if offer.sendToAssistant {
            Button { sendToAssistant(reminder) } label: { Label(AssistantCopy.string("assistant.action"), systemImage: "paperplane") }
        }
        if offer.move {
            Button { move(reminder) } label: { Label(moveTitle(reminder), systemImage: "arrow.left.arrow.right") }
        }
        if offer.stop || offer.delete {
            Divider()
        }
        if offer.stop {
            Button(role: .destructive) { prompts.stopping = reminder } label: {
                Label(RemindersCopy.string("reminders.action.stop.long"), systemImage: "stop.circle")
            }
        }
        if offer.delete {
            Button(role: .destructive) { delete(reminder) } label: {
                Label(RemindersCopy.string("reminders.action.delete.long"), systemImage: "trash")
            }
            .keyboardShortcut(showsKeys ? KeyboardShortcut(.delete, modifiers: .command) : nil)
        }
    }

    /// What A17's menus and keys act on for the focused reminder (DESIGN §3.4).
    func itemActions(for reminder: Reminder) -> ItemActions {
        let offer = offer(for: reminder)
        var actions = ItemActions()
        if offer.complete { actions.markDone = { complete(reminder) } }
        if offer.snooze { actions.snooze = { prompts.choosingDate = reminder } }
        if offer.delete { actions.delete = { delete(reminder) } }
        return actions
    }
}

extension View {
    /// The swipes, context menu and VoiceOver actions of a reminder row (DESIGN §4.3).
    func reminderRowActions(_ reminder: Reminder, actions: ReminderActions) -> some View {
        modifier(ReminderRowActions(reminder: reminder, actions: actions))
    }

    /// Presents the stop dialog and the date sheet asked for by `prompts`.
    func reminderPrompts(_ prompts: ReminderPrompts, actions: ReminderActions) -> some View {
        modifier(ReminderPromptsPresenter(prompts: prompts, actions: actions))
    }
}

private struct ReminderRowActions: ViewModifier {
    let reminder: Reminder
    let actions: ReminderActions

    func body(content: Content) -> some View {
        let offer = actions.offer(for: reminder)
        content
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                if offer.complete {
                    Button { actions.complete(reminder) } label: {
                        Label(actions.completeTitle(reminder, short: true), systemImage: "checkmark")
                    }
                    .tint(Color.hub.tint)
                } else if offer.restore {
                    Button { actions.restore(reminder) } label: {
                        Label(RemindersCopy.string("reminders.action.restore"), systemImage: "arrow.uturn.backward")
                    }
                    .tint(Color.hub.tint)
                }
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if offer.delete, !offer.stop {
                    Button(role: .destructive) { actions.delete(reminder) } label: {
                        Label(RemindersCopy.string("reminders.action.delete"), systemImage: "trash")
                    }
                }
                if offer.stop {
                    Button(role: .destructive) { actions.prompts.stopping = reminder } label: {
                        Label(RemindersCopy.string("reminders.action.stop"), systemImage: "stop.circle")
                    }
                }
                if offer.snooze {
                    Button { actions.prompts.choosingDate = reminder } label: {
                        Label(RemindersCopy.string("reminders.action.snooze"), systemImage: "clock.arrow.circlepath")
                    }
                    .tint(.secondary)
                }
            }
            .contextMenu { actions.menuItems(reminder, showsKeys: true) }
            .accessibilityActions {
                if offer.complete { Button(actions.completeTitle(reminder)) { actions.complete(reminder) } }
                if offer.restore { Button(RemindersCopy.string("reminders.action.restore")) { actions.restore(reminder) } }
                if offer.snooze {
                    Button(RemindersCopy.string("reminders.action.snooze.tomorrow")) {
                        actions.snooze(reminder, to: actions.tomorrow(for: reminder))
                    }
                    Button(RemindersCopy.string("reminders.action.snooze.next_monday")) {
                        actions.snooze(reminder, to: actions.nextMonday(for: reminder))
                    }
                    Button(RemindersCopy.string("reminders.action.snooze.pick")) { actions.prompts.choosingDate = reminder }
                }
                if offer.stop { Button(RemindersCopy.string("reminders.action.stop.long")) { actions.prompts.stopping = reminder } }
                if offer.delete { Button(RemindersCopy.string("reminders.action.delete.long")) { actions.delete(reminder) } }
            }
    }
}

private struct ReminderPromptsPresenter: ViewModifier {
    @Bindable var prompts: ReminderPrompts
    let actions: ReminderActions

    func body(content: Content) -> some View {
        // Centred, not a popover: the question can come from a swipe, a context menu, a key or
        // the detail's "…" menu, and a popover would point at whatever view holds it.
        content
            .alert(
                RemindersCopy.string("reminders.action.stop.confirm.title"),
                isPresented: Binding(get: { prompts.stopping != nil }, set: { if !$0 { prompts.stopping = nil } }),
                presenting: prompts.stopping
            ) { reminder in
                Button(RemindersCopy.string("reminders.action.stop.long"), role: .destructive) { actions.stop(reminder) }
                Button(CommonCopy.cancel, role: .cancel) {}
            } message: { reminder in
                Text(RemindersCopy.string("reminders.action.stop.confirm.message \(reminder.title)"))
            }
            .sensoryFeedback(.warning, trigger: prompts.stopping) { _, new in new != nil }
            .sheet(item: $prompts.choosingDate) { reminder in
                ReminderSnoozeSheet(reminder: reminder) { target in
                    prompts.choosingDate = nil
                    actions.snooze(reminder, to: target)
                }
            }
    }
}
