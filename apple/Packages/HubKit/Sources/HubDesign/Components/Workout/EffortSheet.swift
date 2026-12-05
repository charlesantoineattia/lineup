import HubCore
import SwiftUI

/// The effort sheet (DESIGN §7.3), opened from "Plus" on the runner's effort bar, from a pill
/// of the Bilan and from the log form: the track, the number and its word in `effort(n)`, the
/// legend, the quick-note chips and a free note of 200 characters. Present it at the medium
/// detent. "Passer" closes without a value; "Noter" saves what was given, and nothing when
/// neither the track nor the note was touched. `onClear` adds "Effacer" for a round that has a
/// value already.
public struct EffortSheet: View {
    public static let noteLimit = 200

    let title: String
    let onSave: (_ rpe: Int?, _ note: String) -> Void
    let onSkip: () -> Void
    let onClear: (() -> Void)?
    @State private var rpe: Int?
    @State private var note: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        title: String,
        rpe: Int? = nil,
        note: String = "",
        onSave: @escaping (_ rpe: Int?, _ note: String) -> Void,
        onSkip: @escaping () -> Void = {},
        onClear: (() -> Void)? = nil
    ) {
        self.title = title
        self.onSave = onSave
        self.onSkip = onSkip
        self.onClear = onClear
        _rpe = State(initialValue: rpe)
        _note = State(initialValue: note)
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.xl) {
                    reading
                    VStack(alignment: .leading, spacing: Spacing.s) {
                        EffortTrack(value: $rpe).inScrollView()
                        EffortLegend()
                    }
                    Text(WorkoutCopy.hint)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    notes
                }
                .padding(.horizontal, Spacing.screenMargin)
                .padding(.top, Spacing.s)
                .padding(.bottom, Spacing.xxl)
                .frame(maxWidth: HubSize.readingWidth, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(title)
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { toolbar }
        }
        .tint(Color.hub.tint)
    }

    private var reading: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
            Text(rpe.map(String.init) ?? "–")
                .font(.system(.largeTitle, design: .rounded, weight: .bold).monospacedDigit())
                .foregroundStyle(rpe.map { AnyShapeStyle(Color.hub.effort($0)) } ?? AnyShapeStyle(.tertiary))
                .contentTransition(reduceMotion ? .identity : .numericText(value: Double(rpe ?? 0)))
            Text(rpe.flatMap(EffortScale.word) ?? WorkoutCopy.unrated.capitalizedFirst)
                .font(.title3.weight(.semibold))
                .foregroundStyle(rpe.map { AnyShapeStyle(Color.hub.effort($0)) } ?? AnyShapeStyle(.secondary))
            Spacer(minLength: 0)
        }
        .animation(reduceMotion ? nil : HubMotion.spring, value: rpe)
        .accessibilityElement(children: .combine)
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            FlowLayout(spacing: Spacing.s, lineSpacing: Spacing.xs) {
                ForEach(QuickNote.allCases, id: \.self) { quick in
                    FilterChip(quick.text, isOn: Binding(
                        get: { quick.isSelected(in: note) },
                        set: { _ in note = String(quick.toggled(in: note).prefix(Self.noteLimit)) }
                    ))
                }
            }
            VStack(alignment: .trailing, spacing: Spacing.xs) {
                TextField(WorkoutCopy.notePlaceholder, text: $note, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(2...4)
                    .padding(Spacing.m)
                    .background(.fill.tertiary, in: .rect(cornerRadius: Radius.control, style: .continuous))
                    .onChange(of: note) { _, value in
                        if value.count > Self.noteLimit { note = String(value.prefix(Self.noteLimit)) }
                    }
                Text(verbatim: "\(note.count)/\(Self.noteLimit)")
                    .font(.hub.meta)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button {
                onSkip()
                dismiss()
            } label: {
                Text(WorkoutCopy.skip)
            }
        }
        ToolbarItem(placement: .confirmationAction) {
            Button {
                let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
                if rpe != nil || !text.isEmpty {
                    onSave(rpe, text)
                } else {
                    onSkip()
                }
                dismiss()
            } label: {
                Label(WorkoutCopy.save, systemImage: "checkmark")
            }
            .keyboardShortcut(.defaultAction)
        }
        if let onClear {
            ToolbarItem(placement: .destructiveAction) {
                Button(role: .destructive) {
                    onClear()
                    dismiss()
                } label: {
                    Label(WorkoutCopy.clear, systemImage: "trash")
                }
            }
        }
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
