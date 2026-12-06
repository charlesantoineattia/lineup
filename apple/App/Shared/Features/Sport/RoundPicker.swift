import HubCore
import HubDesign
import SwiftUI

/// "Tour 1 … N" (DESIGN §7.6): tapping pill k sets k rounds done, tapping the last done pill
/// takes it back (`tapRound`).
struct RoundPicker: View {
    let planned: Int
    let done: Int
    let tap: (Int) -> Void
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        FlowLayout(spacing: Spacing.s, lineSpacing: Spacing.s) {
            ForEach(1...max(planned, 1), id: \.self) { round in
                pill(round)
            }
        }
        .sensoryFeedback(.selection, trigger: done)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(SportCopy.string("sport.form.rounds.label \(done) \(planned)"))
    }

    private func pill(_ round: Int) -> some View {
        let isOn = round <= done
        return Button {
            withAnimation(HubMotion.spring) { tap(round) }
        } label: {
            HStack(spacing: Spacing.xs) {
                if isOn {
                    Image(systemName: "checkmark").font(.caption.weight(.bold))
                }
                Text(SportCopy.string("sport.form.round \(round)"))
                    .font(.subheadline.weight(isOn ? .semibold : .regular).monospacedDigit())
            }
            .foregroundStyle(isOn ? AnyShapeStyle(Color.hub.onTint) : AnyShapeStyle(.primary))
            .padding(.horizontal, Spacing.m)
            .padding(.vertical, Spacing.s)
            .background(isOn ? AnyShapeStyle(Color.hub.tint) : AnyShapeStyle(.fill.tertiary), in: .capsule)
            .overlay {
                if contrast == .increased && !isOn { Capsule().strokeBorder(.secondary, lineWidth: 1) }
            }
            .frame(minHeight: HubSize.touchTarget)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(SportCopy.string("sport.form.round \(round)"))
        .accessibilityValue(SportCopy.string(isOn ? "sport.form.round.done" : "sport.form.round.not-done"))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// What the effort editor works on: one round of one exercise.
struct EffortTarget: Identifiable, Hashable {
    let circuit: Int
    let exercise: Int
    let round: Int
    let name: String

    var id: String { "\(circuit):\(exercise):\(round)" }
}

/// The effort of one round, from the log form (DESIGN §7.6): the ten-step track, its word, the
/// quick notes and a free note; "Effacer" and "Noter".
///
/// The runner's effort sheet (A14, `HubDesign`) covers the same ground; this one stays until
/// that sheet takes an "Effacer" action, then the form can use it.
struct LogEffortEditor: View {
    let target: EffortTarget
    let initial: Effort?
    let save: (_ rpe: Int?, _ note: String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var rpe: Int?
    @State private var note: String

    init(target: EffortTarget, initial: Effort?, save: @escaping (_ rpe: Int?, _ note: String) -> Void) {
        self.target = target
        self.initial = initial
        self.save = save
        _rpe = State(initialValue: initial?.rpe)
        _note = State(initialValue: initial?.note ?? "")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.xl) {
                    reading
                    EffortTrack(value: $rpe)
                        .sensoryFeedback(.impact(weight: rpe == 10 ? .heavy : .light), trigger: rpe)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(SportCopy.string("sport.effort.track"))
                        .accessibilityValue(spokenValue)
                        .accessibilityAdjustableAction { direction in
                            switch direction {
                            case .increment: rpe = min((rpe ?? 0) + 1, 10)
                            case .decrement: rpe = max((rpe ?? 2) - 1, 1)
                            @unknown default: break
                            }
                        }
                    legend
                    VStack(alignment: .leading, spacing: Spacing.s) {
                        FlowLayout(spacing: Spacing.s, lineSpacing: Spacing.xs) {
                            ForEach(QuickNote.allCases, id: \.self) { quick in
                                FilterChip(quick.text, isOn: Binding(
                                    get: { quick.isSelected(in: note) },
                                    set: { _ in note = String(quick.toggled(in: note).prefix(LogFormLimits.effortNote)) }
                                ))
                            }
                        }
                        TextField(SportCopy.string("sport.effort.note"), text: $note, axis: .vertical)
                            .lineLimit(1...3)
                            .textFieldStyle(.roundedBorder)
                            .onChange(of: note) { _, value in
                                if value.count > LogFormLimits.effortNote { note = String(value.prefix(LogFormLimits.effortNote)) }
                            }
                    }
                    if initial != nil {
                        Button(role: .destructive) {
                            save(nil, "")
                            dismiss()
                        } label: {
                            Label(SportCopy.string("sport.effort.clear"), systemImage: "eraser")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.roundedRectangle(radius: Radius.control))
                        .controlSize(.large)
                    }
                }
                .padding(Spacing.screenMargin)
            }
            .navigationTitle(SportCopy.string("sport.effort.title \(target.name) \(target.round)"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Label(CommonCopy.cancel, systemImage: "xmark")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        save(rpe, note)
                        dismiss()
                    } label: {
                        Label(SportCopy.string("sport.effort.save"), systemImage: "checkmark")
                    }
                    .disabled(rpe == nil && note.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        #if os(iOS)
        .presentationDetents([.medium, .large])
        #else
        .frame(minWidth: SportMetrics.effortSheetMin.width, minHeight: SportMetrics.effortSheetMin.height)
        #endif
    }

    private var reading: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
            Text(rpe.map(String.init) ?? "–")
                .font(.system(.largeTitle, design: .rounded, weight: .bold).monospacedDigit())
                .foregroundStyle(rpe.map { Color.hub.effort($0) } ?? .secondary)
                .contentTransition(.numericText())
            Text(rpe.flatMap(EffortScale.word) ?? SportCopy.string("sport.effort.unrated"))
                .font(.system(.title3, design: .rounded, weight: .semibold))
                .foregroundStyle(rpe.map { Color.hub.effort($0) } ?? .secondary)
        }
        .animation(.snappy, value: rpe)
        .accessibilityHidden(true)
    }

    private var legend: some View {
        HStack {
            ForEach([3, 5, 7, 10], id: \.self) { value in
                Text(EffortScale.word(value) ?? "")
                    .font(.hub.footnote)
                    .foregroundStyle(.secondary)
                if value != 10 { Spacer(minLength: Spacing.xs) }
            }
        }
        .accessibilityHidden(true)
    }

    private var spokenValue: String {
        guard let rpe else { return SportCopy.string("sport.effort.unrated") }
        return SportCopy.string("sport.effort.value \(rpe) \(EffortScale.word(rpe) ?? "")")
    }
}
