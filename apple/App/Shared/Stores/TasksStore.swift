import Foundation
import HubAPI
import HubCore
import HubDesign
import HubStore
import Observation

/// Tâches de l’assistant (DESIGN §7.11, API §6.3): read-mostly, since tasks are written by asking the assistant.
/// The app skips a day, cancels a task or moves it to the other space.
@Observable @MainActor
final class TasksStore {
    enum Change: Hashable, Sendable {
        /// "Passer aujourd'hui", a repeating task only.
        case skip
        /// "Annuler la tâche".
        case cancel
        /// "Déplacer vers Pro / Perso".
        case move(Space)
    }

    enum Outcome: Sendable {
        case sent
        case queued
        case failed(APIError)
    }

    struct Applied: Sendable {
        let id: String
        let previous: AssistantTask
        let stamp: String
        /// Tells this change from a newer one on the same task.
        let token: UUID
    }

    /// A change the server does not hold yet (behind its toast, on its way, in the outbox),
    /// drawn again on every list the server publishes.
    private struct Overlay {
        let change: Change
        let stamp: String
        let token: UUID
        var isQueued = false
    }

    private(set) var state: Loadable<TasksResponse> = .empty
    private(set) var pendingIDs: Set<String> = []
    /// Tasks cancelled on this device: the list says "annulée" rather than "terminée".
    private(set) var canceledIDs: Set<String> = []
    private(set) var isRefreshing = false
    private var overlays: [String: Overlay] = [:]
    private let repository: Repository
    private var now: Date { repository.now() }

    init(repository: Repository) {
        self.repository = repository
    }

    var tasks: [AssistantTask] { state.value?.tasks ?? [] }

    func task(_ id: String) -> AssistantTask? { tasks.first { $0.id == id } }

    /// GitHub does not answer (`502`): nothing is written until it does (DESIGN §10).
    var isReadOnly: Bool {
        if case .upstream = state.error { return true }
        return false
    }

    func refresh() async {
        isRefreshing = true
        defer { isRefreshing = false }
        await repository.load(.tasks, Routes.Tasks.list(includePast: true), current: state) { self.publish($0) }
        let entries = await repository.stores.outbox.pending
        pendingIDs = Set(entries.compactMap { entry in
            let parts = entry.path.split(separator: "/").map(String.init)
            guard let index = parts.firstIndex(of: "tasks"), parts.count > index + 1 else { return nil }
            return parts[index + 1].removingPercentEncoding ?? parts[index + 1]
        })
        for (id, overlay) in overlays where overlay.isQueued && !pendingIDs.contains(id) {
            overlays[id] = nil
        }
    }

    @discardableResult
    func apply(_ change: Change, to id: String) -> Applied? {
        guard let previous = task(id), previous.state != .past else { return nil }
        switch change {
        case .skip: guard previous.repeats else { return nil }
        case .cancel: break
        case .move(let space): guard previous.space != space else { return nil }
        }
        let applied = Applied(id: id, previous: previous, stamp: LocalStamp.string(now), token: UUID())
        show(change, on: id, stamp: applied.stamp)
        overlays[id] = Overlay(change: change, stamp: applied.stamp, token: applied.token)
        if change == .cancel { canceledIDs.insert(id) }
        return applied
    }

    func revert(_ applied: Applied) {
        overlays[applied.id] = nil
        canceledIDs.remove(applied.id)
        update(applied.id) { $0 = applied.previous }
    }

    func commit(_ change: Change, _ applied: Applied) async -> Outcome {
        let id = applied.id
        let label = TasksCopy.outboxLabel(change, title: applied.previous.title)
        let endpoint: Endpoint<TaskResponse> = switch change {
        case .skip: Routes.Tasks.skip(id)
        case .cancel: Routes.Tasks.cancel(id)
        case .move(let space): Routes.Tasks.setSpace(id, space)
        }
        do throws(APIError) {
            let result = try await repository.send(endpoint, label: label)
            // A newer change on the task, made while this one was out, keeps its overlay and
            // stays on screen until its own send returns.
            let superseded = isSuperseded(applied)
            switch result {
            case .sent(let response):
                pendingIDs.remove(id)
                guard !superseded else { return .sent }
                overlays[id] = nil
                update(id) { $0 = response.task }
                return .sent
            case .queued:
                pendingIDs.insert(id)
                if !superseded { overlays[id]?.isQueued = true }
                return .queued
            }
        } catch {
            if !isSuperseded(applied) { revert(applied) }
            return .failed(error)
        }
    }

    private func isSuperseded(_ applied: Applied) -> Bool {
        overlays[applied.id].map { $0.token != applied.token } ?? false
    }

    /// On screen now, the undo toast, then the send when it goes.
    func perform(_ change: Change, on id: String, toasts: ToastCenter) {
        guard !isReadOnly, let applied = apply(change, to: id) else { return }
        toasts.show(ToastItem(
            TasksCopy.toast(change),
            symbol: TasksCopy.toastSymbol(change),
            symbolColor: .hub.statusOk,
            action: { [weak self] in self?.revert(applied) },
            onExpire: { [weak self] in
                guard let self else { return }
                Task { await self.finish(change, applied, toasts: toasts) }
            }))
    }

    private func finish(_ change: Change, _ applied: Applied, toasts: ToastCenter) async {
        switch await commit(change, applied) {
        case .sent:
            break
        case .queued:
            toasts.show(ToastItem(CommonCopy.pendingSend, symbol: "arrow.triangle.2.circlepath", duration: 3))
        case .failed(let error):
            toasts.show(NoteErrors.failureToast(error, dataFrom: state.fetchedAt) { [weak self] in
                self?.perform(change, on: applied.id, toasts: toasts)
            })
        }
    }

    private func publish(_ loaded: Loadable<TasksResponse>) {
        state = loaded
        for (id, overlay) in overlays {
            show(overlay.change, on: id, stamp: overlay.stamp)
        }
    }

    /// Draws `change` on the task as it is now, whatever it was before.
    private func show(_ change: Change, on id: String, stamp: String) {
        switch change {
        case .skip:
            update(id) { if $0.repeats { $0.done = String(stamp.prefix(10)) } }
        case .cancel:
            update(id) {
                guard $0.state != .past else { return }
                $0.state = .past
                $0.closed = stamp
                $0.next = nil
            }
        case .move(let space):
            update(id) { $0.space = space }
        }
    }

    private func update(_ id: String, _ change: (inout AssistantTask) -> Void) {
        func apply(_ value: inout TasksResponse) {
            if let index = value.tasks.firstIndex(where: { $0.id == id }) { change(&value.tasks[index]) }
        }
        switch state {
        case .empty:
            break
        case .cached(var value, let at):
            apply(&value)
            state = .cached(value, at: at)
        case .fresh(var value, let at):
            apply(&value)
            state = .fresh(value, at: at)
        case .failed(let error, var value?):
            apply(&value)
            state = .failed(error, lastValue: value)
        case .failed:
            break
        }
    }
}
