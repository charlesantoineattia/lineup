import HubCore
import SwiftUI

/// The stepped track of ten effort segments (DESIGN §7.3), used by the `EffortBar`, the effort
/// sheet, the Bilan and the log form. A tap on a segment or a drag across the track sets the
/// value; lifting the finger calls `onCommit`. Segments up to the value light up in `effort(n)`,
/// the others stay dim, and the number is always shown. VoiceOver reads it as one adjustable
/// element: "Ressenti, 7 sur 10, Dur".
///
/// The value under the finger lives in gesture state, so a drag the system cancels leaves
/// nothing behind. Inside a scroll view (`inScrollView()`), a tap commits and a drag starts
/// only once the finger has moved sideways, so a vertical scroll that starts on the track
/// scrolls and rates nothing.
public struct EffortTrack: View {
    @Binding var value: Int?
    let onCommit: (Int) -> Void
    var height: CGFloat = HubSize.effortTrack
    var scrolls = false
    @GestureState private var dragged: Int?
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(value: Binding<Int?>, onCommit: @escaping (Int) -> Void = { _ in }) {
        _value = value
        self.onCommit = onCommit
    }

    /// The same track at another height: 44 pt for the compact rows of the Bilan's "À noter".
    public func trackHeight(_ height: CGFloat) -> EffortTrack {
        var copy = self
        copy.height = height
        return copy
    }

    /// For a track inside a scroll view: tap to rate, sideways drag only.
    public func inScrollView() -> EffortTrack {
        var copy = self
        copy.scrolls = true
        return copy
    }

    private var shown: Int? { dragged ?? value }
    private var dragging: Bool { dragged != nil }

    public var body: some View {
        GeometryReader { proxy in
            let segments = HStack(spacing: Spacing.xxs) {
                ForEach(Array(EffortScale.range), id: \.self) { rpe in
                    segment(rpe)
                }
            }
            .contentShape(.rect)
            if scrolls {
                segments
                    .gesture(tap(width: proxy.size.width))
                    .simultaneousGesture(drag(width: proxy.size.width, minimumDistance: 12))
            } else {
                segments.gesture(drag(width: proxy.size.width, minimumDistance: 0))
            }
        }
        .frame(height: height)
        .sensoryFeedback(trigger: shown) { _, new in
            guard let new else { return nil }
            return .impact(weight: new == 10 ? .heavy : .light)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(WorkoutCopy.effortLabel)
        .accessibilityValue(value.map(WorkoutCopy.effortValue) ?? WorkoutCopy.unrated)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: set(min((value ?? 0) + 1, EffortScale.range.upperBound), commit: true)
            case .decrement: set(max((value ?? 2) - 1, EffortScale.range.lowerBound), commit: true)
            @unknown default: break
            }
        }
    }

    private func segment(_ rpe: Int) -> some View {
        let lit = shown.map { rpe <= $0 } ?? false
        let chosen = shown == rpe
        let color = Color.hub.effort(rpe)
        let shape = RoundedRectangle.hub(rpe == 1 || rpe == 10 ? Radius.control : Radius.thumbnail / 2)
        return ZStack {
            shape.fill(color.opacity(lit ? 1 : 0.22))
            if contrast == .increased || chosen {
                shape.strokeBorder(chosen ? Color.primary.opacity(0.9) : color, lineWidth: chosen ? 2 : 1)
            }
            Text(String(rpe))
                .font(.system(height < HubSize.effortTrack ? .subheadline : .callout, design: .rounded, weight: chosen ? .bold : .semibold).monospacedDigit())
                .foregroundStyle(lit ? Color.hub.onEffort(rpe) : Color.primary.opacity(0.8))
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        }
        .scaleEffect(chosen && dragging && !reduceMotion ? 1.08 : 1, anchor: .bottom)
        .animation(reduceMotion ? nil : HubMotion.spring, value: shown)
        .animation(reduceMotion ? nil : HubMotion.spring, value: dragging)
    }

    private func rpe(at x: CGFloat, width: CGFloat) -> Int {
        EffortScale.rpe(atFraction: width > 0 ? x / width : 0)
    }

    /// A drag that counts only while it is mostly sideways (always, with no minimum distance).
    private func drag(width: CGFloat, minimumDistance: CGFloat) -> some Gesture {
        let sideways: (DragGesture.Value) -> Bool = { gesture in
            minimumDistance == 0 || abs(gesture.translation.width) > abs(gesture.translation.height)
        }
        return DragGesture(minimumDistance: minimumDistance)
            .updating($dragged) { gesture, state, _ in
                state = sideways(gesture) ? rpe(at: gesture.location.x, width: width) : nil
            }
            .onEnded { gesture in
                guard sideways(gesture) else { return }
                set(rpe(at: gesture.location.x, width: width), commit: true)
            }
    }

    private func tap(width: CGFloat) -> some Gesture {
        SpatialTapGesture()
            .onEnded { tap in set(rpe(at: tap.location.x, width: width), commit: true) }
    }

    private func set(_ rpe: Int, commit: Bool) {
        if value != rpe { value = rpe }
        if commit { onCommit(rpe) }
    }
}

/// "Facile · Modéré · Dur · À bloc" under a track: the two middle words centred under 5 and 7,
/// the ends flush with the track.
public struct EffortLegend: View {
    public init() {}

    public var body: some View {
        Text(verbatim: " ")
            .frame(maxWidth: .infinity)
            .overlay(alignment: .leading) { Text(EffortScale.word(3) ?? "") }
            .overlay(alignment: .trailing) { Text(EffortScale.word(10) ?? "") }
            .overlay {
                GeometryReader { proxy in
                    ForEach([5, 7], id: \.self) { rpe in
                        Text(EffortScale.word(rpe) ?? "")
                            .fixedSize()
                            .position(x: proxy.size.width * (Double(rpe) - 0.5) / 10, y: proxy.size.height / 2)
                    }
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
    }
}
