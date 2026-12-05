import HubAPI
import HubCore
import HubDesign
import SwiftUI

/// The writes on a log that end in a toast (DESIGN §4.4, §7.6): delete behind "Annuler", and
/// what a save says once it is done or queued.
@MainActor
struct SportLogActions {
    let logs: LogsStore
    let guides: GuidesStore
    let toasts: ToastCenter

    /// "Séance supprimée · Annuler": the card leaves now, the `DELETE` waits for the toast.
    func delete(_ log: WorkoutLog) {
        let id = log.id
        let logs = self.logs
        withAnimation(HubMotion.rowClear) { logs.hide(id) }
        toasts.show(ToastItem(
            SportCopy.string("sport.toast.deleted"),
            symbol: "trash",
            action: { withAnimation(HubMotion.spring) { logs.restore(id) } },
            onExpire: { send(delete: log) }
        ))
    }

    /// The `DELETE` itself; a failure says why and offers "Réessayer".
    private func send(delete log: WorkoutLog) {
        let actions = self
        Task { @MainActor in
            if let error = await actions.logs.delete(log) {
                actions.toasts.show(Self.failure(error, retry: actions.retry(error, log)))
            } else {
                await actions.guides.load(guide: log.guideID)
            }
        }
    }

    private func retry(_ error: APIError, _ log: WorkoutLog) -> (@MainActor () -> Void)? {
        guard ErrorCopy.isRetryable(SportErrors.errorCase(error)) else { return nil }
        let actions = self
        return {
            withAnimation(HubMotion.rowClear) { actions.logs.hide(log.id) }
            actions.send(delete: log)
        }
    }

    /// The toast after a save: "Séance ajoutée", "Séance mise à jour", or the outbox's.
    func announce(_ outcome: LogsStore.SaveOutcome, isNew: Bool) {
        switch outcome {
        case .saved:
            toasts.show(ToastItem(
                SportCopy.string(isNew ? "sport.toast.added" : "sport.toast.updated"),
                symbol: "checkmark",
                symbolColor: .hub.statusOk
            ))
        case .queued:
            toasts.show(ToastItem(Self.queuedMessage, symbol: "arrow.triangle.2.circlepath", symbolColor: .hub.statusPendingText, duration: 6))
        case .failed(let error):
            toasts.show(Self.failure(error))
        }
    }

    static var queuedMessage: String {
        #if os(macOS)
        SportCopy.string("sport.toast.queued.mac")
        #else
        SportCopy.string("sport.toast.queued")
        #endif
    }

    static func failure(_ error: APIError, retry: (@MainActor () -> Void)? = nil) -> ToastItem {
        ToastItem(
            SportCopy.message(for: error),
            symbol: "exclamationmark.triangle.fill",
            symbolColor: .hub.statusAttention,
            actionTitle: CommonCopy.retry,
            duration: 6,
            action: retry
        )
    }
}

extension View {
    /// What a log card can do from a long press, a right click, VoiceOver and the Mac's
    /// Élément menu (DESIGN §4.3: Modifier, Supprimer; §3.4: ⌘⌫). A log still waiting in the
    /// outbox to be created has no server id yet: both wait until it is sent.
    func logCardActions(
        _ log: WorkoutLog, waitingToBeSent: Bool,
        edit: @escaping @MainActor () -> Void, delete: @escaping @MainActor () -> Void
    ) -> some View {
        let itemDelete: (@MainActor () -> Void)? = waitingToBeSent ? nil : delete
        return self
        .contextMenu {
            if waitingToBeSent {
                Label(SportCopy.string("sport.log.waiting.short"), systemImage: "arrow.triangle.2.circlepath")
            }
            Button(action: edit) { Label(CommonCopy.edit, systemImage: "pencil") }
                .disabled(waitingToBeSent)
            Button(role: .destructive, action: delete) { Label(CommonCopy.delete, systemImage: "trash") }
                .disabled(waitingToBeSent)
        }
        .accessibilityActions {
            if !waitingToBeSent {
                Button(CommonCopy.edit, action: edit)
                Button(CommonCopy.delete, action: delete)
            }
        }
        .focusedValue(\.itemActions, ItemActions(delete: itemDelete))
    }
}
