import SwiftUI

/// The width a screen lays itself out from, and whether it is past the screen's breakpoint
/// (DESIGN §19.3). The one way a screen reads its own size: never `onGeometryChange` into its
/// own state.
///
/// A screen that changes its layout from its own size can change that size in turn (the bars,
/// the safe area, a toolbar item that comes and goes). Set from inside the layout pass, the
/// value then flips forever and the system kills the app: seen on the unfolded Duo held in
/// landscape in the food journal and the cooking stepper, which compared the width with the
/// height. So the breakpoint reads the width alone, with a gap between the widths that turn it
/// on and off, and `measuresWidth(_:)` applies the measure after the pass and holds a width
/// that keeps changing until it settles.
public struct MeasuredWidth: Equatable, Sendable {
    public let wideFrom: CGFloat
    public let narrowBelow: CGFloat
    /// The container's width in whole points; 0 until it is measured.
    public private(set) var value: CGFloat = 0
    public private(set) var isWide = false

    /// `wideFrom` turns `isWide` on; it goes off under `narrowBelow` (40 pt less by default).
    /// With no breakpoint the value alone is read.
    public init(wideFrom: CGFloat = .infinity, narrowBelow: CGFloat? = nil) {
        self.wideFrom = wideFrom
        self.narrowBelow = min(narrowBelow ?? wideFrom - 40, wideFrom)
    }

    /// The state after the container measured `width`.
    public func measured(_ width: CGFloat) -> MeasuredWidth {
        var next = self
        next.value = max(width, 0).rounded()
        next.isWide = isWide ? next.value >= narrowBelow : next.value >= wideFrom
        return next
    }
}

extension View {
    /// Keeps `width` in step with this view's width, applied after the layout pass. A width
    /// that keeps changing (more than `SplitFlips` allows) is held and applied once it settles.
    public func measuresWidth(_ width: Binding<MeasuredWidth>) -> some View {
        modifier(WidthMeasure(width: width))
    }
}

private struct WidthMeasure: ViewModifier {
    @Binding var width: MeasuredWidth
    @State private var flips = SplitFlips(limit: 6, window: 1.5)
    @State private var held: Task<Void, Never>?

    func body(content: Content) -> some View {
        content.onGeometryChange(for: CGFloat.self) { $0.size.width.rounded() } action: { new in
            guard width.measured(new) != width else { return }
            Task { @MainActor in apply(new) }
        }
    }

    @MainActor private func apply(_ new: CGFloat) {
        let next = width.measured(new)
        guard next != width else { return }
        held?.cancel()
        if flips.allow(at: .now) {
            held = nil
            width = next
            return
        }
        // The layout is fighting its own size: keep the current one, try again once it settles.
        let wait = flips.window
        held = Task { @MainActor in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { return }
            width = width.measured(new)
        }
    }
}
