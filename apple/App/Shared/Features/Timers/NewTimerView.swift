import HubCore
import HubDesign
import SwiftUI

/// "Nouveau minuteur" (DESIGN §7.8): a duration wheel, common durations, an optional name. The
/// timer gets a `free:<uuid>` key. Pushed from Minuteurs, or a sheet of its own (`isRoot`).
struct NewTimerView: View {
    let isRoot: Bool
    @Environment(TimerEngine.self) private var engine
    @Environment(\.dismiss) private var dismiss
    @State private var hours = 0
    @State private var minutes = 5
    @State private var seconds = 0
    @State private var name = ""
    @FocusState private var nameFocused: Bool

    private var total: Int { hours * 3600 + minutes * 60 + seconds }

    var body: some View {
        Form {
            Section {
                VStack(spacing: Spacing.s) {
                    Text(verbatim: Formatters.clock(Double(total)))
                        .font(.system(.largeTitle, design: .rounded, weight: .light))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .animation(HubMotion.spring, value: total)
                        .frame(maxWidth: .infinity)
                        .accessibilityHidden(true)
                    wheels
                }
            } header: {
                Text(TimersCopy.duration).hubSectionHeaderStyle()
            }
            Section {
                FlowLayout(spacing: Spacing.s, lineSpacing: Spacing.s) {
                    ForEach([60, 180, 300, 600, 900, 1200, 1800, 2700, 3600], id: \.self) { preset in
                        Button {
                            set(preset)
                        } label: {
                            Text(Formatters.duration(preset))
                                .font(.hub.number(.subheadline, weight: preset == total ? .bold : .medium))
                                .padding(.horizontal, Spacing.m)
                                .frame(minHeight: HubSize.touchTarget - 8)
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .tint(preset == total ? Color.hub.tint : Color.secondary)
                        .accessibilityAddTraits(preset == total ? .isSelected : [])
                    }
                }
                .padding(.vertical, Spacing.xs)
            } header: {
                Text(TimersCopy.presets).hubSectionHeaderStyle()
            }
            Section {
                TextField(TimersCopy.name, text: $name, prompt: Text(TimersCopy.namePlaceholder))
                    .labelsHidden()
                    .focused($nameFocused)
                    .submitLabel(.go)
                    .onSubmit(start)
            } header: {
                Text(TimersCopy.name).hubSectionHeaderStyle()
            }
        }
        .formStyle(.grouped)
        .navigationTitle(TimersCopy.newTimer)
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            if isRoot {
                ToolbarItem(placement: .cancellationAction) {
                    #if os(macOS)
                    Button(CommonCopy.cancel) { dismiss() }
                    #else
                    Button(CommonCopy.cancel, systemImage: "xmark") { dismiss() }
                    #endif
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                // The Mac shows a toolbar Label as its icon alone: there the buttons carry words.
                #if os(macOS)
                Button(TimersCopy.start, action: start)
                    .disabled(total == 0)
                #else
                Button(TimersCopy.start, systemImage: "play.fill", action: start)
                    .disabled(total == 0)
                #endif
            }
        }
        .sensoryFeedback(.selection, trigger: total)
    }

    @ViewBuilder
    private var wheels: some View {
        #if os(iOS)
        HStack(spacing: 0) {
            wheel($hours, range: 0..<24, unit: TimersCopy.hoursUnit)
            wheel($minutes, range: 0..<60, unit: TimersCopy.minutesUnit)
            wheel($seconds, range: 0..<60, unit: TimersCopy.secondsUnit)
        }
        .frame(height: 160)
        #else
        HStack(spacing: Spacing.xxl) {
            stepper($hours, range: 0...23, step: 1, unit: TimersCopy.hoursUnit)
            stepper($minutes, range: 0...59, step: 1, unit: TimersCopy.minutesUnit)
            stepper($seconds, range: 0...55, step: 5, unit: TimersCopy.secondsUnit)
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, Spacing.s)
        #endif
    }

    #if os(iOS)
    private func wheel(_ value: Binding<Int>, range: Range<Int>, unit: String) -> some View {
        Picker(unit, selection: value) {
            ForEach(range, id: \.self) { number in
                Text(verbatim: "\(number)").monospacedDigit().tag(number)
            }
        }
        .pickerStyle(.wheel)
        .labelsHidden()
        .overlay(alignment: .trailing) {
            Text(unit)
                .font(.body.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.trailing, Spacing.s)
                .allowsHitTesting(false)
        }
        .frame(maxWidth: .infinity)
        .accessibilityLabel(unit)
    }
    #else
    private func stepper(_ value: Binding<Int>, range: ClosedRange<Int>, step: Int, unit: String) -> some View {
        HStack(spacing: Spacing.s) {
            Text(verbatim: "\(value.wrappedValue) \(unit)")
                .font(.hub.number(.body, weight: .medium))
                .frame(minWidth: 52, alignment: .trailing)
            Stepper(unit, value: value, in: range, step: step)
                .labelsHidden()
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
    #endif

    private func set(_ preset: Int) {
        hours = preset / 3600
        minutes = (preset % 3600) / 60
        seconds = preset % 60
    }

    private func start() {
        guard total > 0 else { return }
        let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
        engine.start(
            key: KitchenTimer.freeKey(),
            label: label.isEmpty ? TimersCopy.defaultLabel(seconds: total) : label,
            guide: "",
            seconds: TimeInterval(total)
        )
        dismiss()
    }
}

#Preview("Nouveau minuteur") {
    NavigationStack { NewTimerView(isRoot: true) }
        .previewEnvironment()
}
