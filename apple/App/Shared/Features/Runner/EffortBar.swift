import HubCore
import HubDesign
import SwiftUI

/// The effort bar (DESIGN §7.3): it slides up above the controls when a work step ends, never
/// over the ring. "Ressenti · Pompes · Tour 2/3" over the stepped track; lifting the finger
/// saves at once. A 2 pt line drains while it stays. "Plus", or a swipe up, opens the effort
/// sheet with the quick notes.
struct EffortBar: View {
    let prompt: WorkoutEngine.Prompt
    let live: WorkoutEngine.Live
    let more: () -> Void

    @Environment(WorkoutEngine.self) private var engine
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragged: Int?
    @State private var savedAt: Date?

    private var exercise: ExercisePlan? {
        guard live.guide.sessions.indices.contains(live.session) else { return nil }
        return live.guide.sessions[live.session].exercise(at: prompt.ref)
    }

    private var rounds: Int {
        guard live.guide.sessions.indices.contains(live.session),
              live.guide.sessions[live.session].circuits.indices.contains(prompt.ref.circuit)
        else { return 1 }
        return max(1, live.guide.sessions[live.session].circuits[prompt.ref.circuit].rounds)
    }

    private var current: Effort? { engine.effort(prompt.ref, round: prompt.round) }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            header
            EffortTrack(value: Binding(get: { dragged ?? current?.rpe }, set: { dragged = $0 })) { rpe in
                engine.ratePrompt(rpe: rpe, note: current?.note ?? "")
                dragged = nil
                withAnimation(HubMotion.adapted(HubMotion.spring, reduceMotion: reduceMotion)) { savedAt = .now }
                AccessibilityNotification.Announcement(RunnerCopy.string("runner.effort.saved")).post()
            }
        }
        .padding(.horizontal, Spacing.m)
        .padding(.top, Spacing.m)
        .padding(.bottom, Spacing.m + 2)
        .background(.regularMaterial, in: .rect(cornerRadius: Radius.card, style: .continuous))
        .overlay(alignment: .bottom) { drain }
        .clipShape(.rect(cornerRadius: Radius.card, style: .continuous))
        .overlay { RoundedRectangle.hub(Radius.card).strokeBorder(Color.hub.runnerText.opacity(0.08), lineWidth: 1) }
        .hubFloatingShadow()
        .gesture(
            DragGesture(minimumDistance: 24).onEnded { value in
                if value.translation.height < -24, abs(value.translation.width) < 60 { more() }
            }
        )
        .task(id: savedAt) {
            guard savedAt != nil else { return }
            try? await Task.sleep(for: .seconds(1.8))
            withAnimation(HubMotion.adapted(HubMotion.spring, reduceMotion: reduceMotion)) { savedAt = nil }
        }
    }

    /// One line when it fits. Otherwise (large text sizes) the buttons drop their words and stay
    /// beside the title, which wraps, so the bar does not take the room the exercise needs.
    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                title.fixedSize()
                Spacer(minLength: Spacing.xs)
                buttons(iconOnly: false)
            }
            HStack(alignment: .center, spacing: Spacing.xs) {
                title
                    .frame(maxWidth: .infinity, alignment: .leading)
                buttons(iconOnly: true)
            }
        }
        .frame(minHeight: 28)
    }

    private var title: some View {
        Text(RunnerCopy.effortTitle(exercise?.name ?? "", round: prompt.round, of: rounds))
            .font(.subheadline.weight(.semibold))
            .lineLimit(2)
    }

    @ViewBuilder private func buttons(iconOnly: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
            if savedAt != nil {
                Group {
                    if iconOnly {
                        Image(systemName: "checkmark.circle.fill")
                            .accessibilityLabel(RunnerCopy.string("runner.effort.saved"))
                    } else {
                        Label(RunnerCopy.string("runner.effort.saved"), systemImage: "checkmark.circle.fill")
                            .labelStyle(.titleAndIcon)
                    }
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.hub.statusOkText)
                .transition(.opacity)
            }
            Button(action: more) {
                Group {
                    if iconOnly {
                        Image(systemName: "chevron.up")
                            .hubTouchTarget()
                    } else {
                        Label(RunnerCopy.string("runner.effort.more"), systemImage: "chevron.up")
                            .labelStyle(.titleAndIcon)
                            .hubTouchTarget(width: false)
                    }
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.hub.tint)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(RunnerCopy.string("runner.effort.more"))
            Button {
                engine.dismissPrompt()
            } label: {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(.secondary)
                    .hubTouchTarget()
            }
            .buttonStyle(.plain)
            .accessibilityLabel(RunnerCopy.string("runner.effort.dismiss"))
        }
    }

    private var drain: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: engine.isPaused)) { context in
            GeometryReader { proxy in
                Rectangle()
                    .fill(Color.hub.runnerText.opacity(0.55))
                    .frame(width: proxy.size.width * engine.promptLeft(at: context.date), height: 2)
            }
            .frame(height: 2)
        }
        .accessibilityHidden(true)
    }
}
