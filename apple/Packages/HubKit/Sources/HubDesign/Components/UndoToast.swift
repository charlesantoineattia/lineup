import SwiftUI

/// One toast: "Rappel terminé · Annuler" for 5 s (DESIGN §4.4), or a failure with "Réessayer".
/// The write waits behind it: `onExpire` sends it, `action` cancels or retries it.
@MainActor
public struct ToastItem: Identifiable, Equatable {
    public let id: UUID
    public var message: String
    public var symbol: String?
    public var symbolColor: Color?
    public var actionTitle: String?
    public var duration: TimeInterval
    public var action: (@MainActor () -> Void)?
    public var onExpire: (@MainActor () -> Void)?

    public init(
        _ message: String,
        symbol: String? = nil,
        symbolColor: Color? = nil,
        actionTitle: String? = CommonCopy.undo,
        duration: TimeInterval = 5,
        action: (@MainActor () -> Void)? = nil,
        onExpire: (@MainActor () -> Void)? = nil
    ) {
        id = UUID()
        self.message = message
        self.symbol = symbol
        self.symbolColor = symbolColor
        self.actionTitle = action == nil ? nil : actionTitle
        self.duration = duration
        self.action = action
        self.onExpire = onExpire
    }

    public nonisolated static func == (lhs: ToastItem, rhs: ToastItem) -> Bool { lhs.id == rhs.id }
}

/// Owns the live toast and its timer, outside any view, so a pending write is never lost:
/// it is sent when the toast expires, when another toast replaces it, when the app leaves the
/// foreground or when the view showing it goes away. Only "Annuler" drops it.
@MainActor @Observable
public final class ToastCenter {
    public private(set) var current: ToastItem?
    public private(set) var startedAt = Date.now
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private let announces: Bool

    public init(announces: Bool = true) {
        self.announces = announces
    }

    /// Shows `item`; a toast still on screen is committed first.
    public func show(_ item: ToastItem) {
        commit()
        current = item
        startedAt = .now
        if announces { announce(item) }
        let id = item.id
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(item.duration))
            guard !Task.isCancelled else { return }
            self?.expire(id)
        }
    }

    /// The toast's button: undo (or retry). The pending write is dropped.
    public func performAction() {
        guard let item = take() else { return }
        item.action?()
    }

    /// Sends the pending write now and hides the toast.
    public func commit() {
        guard let item = take() else { return }
        item.onExpire?()
    }

    func expire(_ id: UUID) {
        guard current?.id == id else { return }
        commit()
    }

    private func take() -> ToastItem? {
        timer?.cancel()
        timer = nil
        let item = current
        current = nil
        return item
    }

    private func announce(_ item: ToastItem) {
        let text = [item.message, item.actionTitle].compactMap { $0 }.joined(separator: ", ")
        AccessibilityNotification.Announcement(text).post()
    }
}

/// The capsule itself, on `.regularMaterial` with the one floating shadow.
public struct UndoToast: View {
    let item: ToastItem
    let startedAt: Date
    let perform: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .subheadline) private var ringSize = 22

    public init(_ item: ToastItem, startedAt: Date = .now, perform: @escaping () -> Void = {}) {
        self.item = item
        self.startedAt = startedAt
        self.perform = perform
    }

    public var body: some View {
        HStack(spacing: Spacing.m) {
            countdown
            Text(item.message)
                .font(.subheadline.weight(.medium))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            if let title = item.actionTitle {
                Rectangle()
                    .fill(.separator)
                    .frame(width: 1, height: 18)
                Button(action: perform) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.hub.tint)
                        .frame(minHeight: HubSize.touchTarget)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .keyboardShortcut("z", modifiers: .command)
            }
        }
        .padding(.leading, Spacing.m)
        .padding(.trailing, item.actionTitle == nil ? Spacing.l : Spacing.l + 2)
        .frame(minHeight: 48)
        .background(.regularMaterial, in: .capsule)
        .overlay { Capsule().strokeBorder(.separator.opacity(0.5), lineWidth: 0.5) }
        .hubFloatingShadow()
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: item.actionTitle ?? item.message) { perform() }
    }

    /// The leading symbol sits in a ring that drains over the toast's life.
    private var countdown: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
            let left = max(0, 1 - context.date.timeIntervalSince(startedAt) / item.duration)
            ZStack {
                Circle().stroke(.quaternary, lineWidth: 2)
                Circle()
                    .trim(from: 0, to: reduceMotion ? 1 : left)
                    .stroke(Color.hub.tint, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: item.symbol ?? "arrow.uturn.backward")
                    .font(.system(size: ringSize * 0.48, weight: .bold))
                    .foregroundStyle(item.symbolColor ?? Color.hub.tint)
            }
            .frame(width: ringSize, height: ringSize)
        }
        .accessibilityHidden(true)
    }
}

extension View {
    /// Shows the center's toast above the bottom edge of the content, inside its safe area, so
    /// it never slides under the Duo's side strip (DESIGN §19.2 rule 7). The pending write is
    /// sent when the toast expires, when the app leaves the foreground or when this view goes.
    public func undoToast(_ center: ToastCenter) -> some View {
        modifier(UndoToastPresenter(center: center, shows: true, ownsWrite: true))
    }

    /// The toast drawn inside one tab of the iPhone's tab view: that tab's safe area ends above
    /// the floating tab bar, the Now bar and Recherche's search field, so the toast never
    /// covers them nor takes their first tap (R9). Switching tabs keeps the toast and its
    /// write: `undoToastLifecycle` at the root sends it.
    public func undoToastInTab(_ center: ToastCenter) -> some View {
        modifier(UndoToastPresenter(center: center, shows: true, ownsWrite: false))
    }

    /// Around the tab view: sends the pending write when the app leaves the foreground or the
    /// view goes, and gives the light haptic, but draws nothing (each tab draws the toast).
    public func undoToastLifecycle(_ center: ToastCenter) -> some View {
        modifier(UndoToastPresenter(center: center, shows: false, ownsWrite: true))
    }
}

struct UndoToastPresenter: ViewModifier {
    let center: ToastCenter
    /// Draws the toast.
    let shows: Bool
    /// Sends the write on leaving the foreground or on disappearing, and gives the haptic.
    let ownsWrite: Bool
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if shows, let current = center.current {
                    UndoToast(current, startedAt: center.startedAt) { center.performAction() }
                        .padding(.horizontal, Spacing.l)
                        .padding(.bottom, Spacing.m)
                        .transition(HubMotion.slide(edge: .bottom, reduceMotion: reduceMotion))
                        .id(current.id)
                }
            }
            .animation(HubMotion.adapted(HubMotion.spring, reduceMotion: reduceMotion), value: center.current?.id)
            .onChange(of: scenePhase) { _, phase in
                if ownsWrite, phase == .background { center.commit() }
            }
            .onDisappear { if ownsWrite { center.commit() } }
            .sensoryFeedback(.impact(weight: .light), trigger: center.current?.id) { _, new in ownsWrite && new != nil }
    }
}
