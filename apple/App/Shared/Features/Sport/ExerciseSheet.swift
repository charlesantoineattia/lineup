import HubCore
import HubDesign
import HubStore
import SwiftUI

/// Everything about one exercise (DESIGN §7.2): its picture, amount, load and rest, the whole
/// cue, where it sits in the session, and the last three times it was logged.
struct ExerciseSheet: View {
    let guideID: String
    let session: Int
    let ref: ExerciseRef
    /// Set when the programme presents it as its inspector; a deep link's sheet is the router's.
    var close: (() -> Void)?
    @Environment(GuidesStore.self) private var guides
    @Environment(LogsStore.self) private var logs
    @Environment(Router.self) private var router

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xl) {
                if let plan {
                    content(plan.exercise, circuit: plan.circuit)
                } else if guides.guides[guideID]?.error != nil {
                    EmptyState(CommonCopy.string("error.not_found"), symbol: "questionmark.folder")
                } else {
                    SportSkeleton(rows: 3)
                }
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.vertical, Spacing.l)
            .hubReadingWidth()
        }
        .sportFeedBackground()
        #if os(iOS)
        // The name heads the content in large type; the bar keeps only "Fermer".
        .toolbarTitleDisplayMode(.inline)
        .presentationDetents([.medium, .large])
        .presentationPlacement(.trailing)
        .presentationContentInteraction(.scrolls)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button { if let close { close() } else { router.dismiss() } } label: {
                    Label(CommonCopy.close, systemImage: "xmark")
                }
            }
        }
        .task {
            if guides.guide(guideID) == nil { await guides.load(guide: guideID) }
            if let name = plan?.exercise.name { await logs.loadHistory(of: name, guideID: guideID) }
        }
        #if os(macOS)
        .frame(
            minWidth: close == nil ? SportMetrics.exerciseSheetMin.width : nil,
            idealWidth: close == nil ? SportMetrics.formSheetIdealWidth : nil,
            minHeight: close == nil ? SportMetrics.exerciseSheetMin.height : nil)
        #endif
    }

    @ViewBuilder private func content(_ exercise: ExercisePlan, circuit: CircuitPlan) -> some View {
        if let image = exercise.imageName {
            ZoomableImage(name: image, label: exercise.name)
        }
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(exercise.name)
                .font(.system(.title, design: .rounded, weight: .bold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if !exercise.amount.isEmpty {
                Text(exercise.amount)
                    .font(.hub.number(.title3, weight: .medium))
                    .foregroundStyle(.primary)
            }
            FlowLayout(spacing: Spacing.xs, lineSpacing: Spacing.xs) {
                if !exercise.load.isEmpty {
                    Chip(exercise.load, symbol: "scalemass")
                }
                if let rest = restSeconds(exercise, circuit: circuit), rest > 0 {
                    Chip(SportCopy.string("sport.exercise.rest \(Formatters.duration(rest))"), symbol: "pause.circle")
                }
            }
        }

        if !exercise.instructions.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.s) {
                SportSectionTitle(title: SportCopy.string("sport.exercise.instructions"))
                Text(exercise.instructions)
                    .font(.hub.body)
                    .lineSpacing(Spacing.xxs)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }

        Label {
            Text(SportCopy.string("sport.exercise.in-session \(circuitName(circuit)) \(SportCopy.rounds(circuit.rounds))"))
        } icon: {
            Image(systemName: "arrow.triangle.2.circlepath")
        }
        .labelStyle(SportCompactLabelStyle())
        .font(.hub.rowContext)
        .foregroundStyle(.secondary)

        LastTimes(entries: lastTimes(exercise.name), isLoading: isLoadingHistory(exercise.name))
    }

    // MARK: Data

    private var plan: (exercise: ExercisePlan, circuit: CircuitPlan)? {
        guard let guide = guides.guide(guideID), guide.sessions.indices.contains(session) else { return nil }
        let circuits = guide.sessions[session].circuits
        guard circuits.indices.contains(ref.circuit), circuits[ref.circuit].exercises.indices.contains(ref.exercise) else { return nil }
        return (circuits[ref.circuit].exercises[ref.exercise], circuits[ref.circuit])
    }

    private func circuitName(_ circuit: CircuitPlan) -> String {
        circuit.name.isEmpty ? SportCopy.string("sport.circuit.untitled") : circuit.name
    }

    private func restSeconds(_ exercise: ExercisePlan, circuit: CircuitPlan) -> Int? {
        exercise.rest ?? (circuit.restBetweenExercises > 0 ? circuit.restBetweenExercises : nil)
    }

    private func isLoadingHistory(_ name: String) -> Bool {
        if case .empty = logs.history(of: name, guideID: guideID) { return true }
        return false
    }

    /// The server's history; when it cannot answer, the programme's cached logs.
    private func lastTimes(_ name: String) -> [ExerciseHistory.Entry] {
        if let entries = logs.history(of: name, guideID: guideID).value?.entries, !entries.isEmpty {
            return Array(entries.prefix(3))
        }
        let cached = (logs.allLogs.filter { $0.guideID == guideID } + guides.recentLogs(guideID))
        var seen: Set<String> = []
        return cached.sorted { $0.sortDate > $1.sortDate }
            .filter { seen.insert($0.id).inserted }
            .compactMap { log in
                log.circuits.flatMap(\.exercises).first { $0.name == name }.map { exercise in
                    ExerciseHistory.Entry(
                        logID: log.id, day: log.day, session: log.session, reps: exercise.reps, load: exercise.load,
                        done: exercise.done, efforts: exercise.efforts)
                }
            }
            .prefix(3)
            .map { $0 }
    }
}

/// "Dernières fois": day, reps and load, and the effort of each round.
private struct LastTimes: View {
    let entries: [ExerciseHistory.Entry]
    let isLoading: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            SportSectionTitle(title: SportCopy.string("sport.exercise.last-times"))
            VStack(spacing: 0) {
                if entries.isEmpty {
                    if isLoading {
                        SportSkeleton(rows: 2).padding(.horizontal, Spacing.m)
                    } else {
                        Text(SportCopy.string("sport.exercise.last-times.empty"))
                            .font(.hub.body)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(Spacing.cardPadding)
                    }
                } else {
                    ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                        if index > 0 { Divider().padding(.leading, Spacing.cardPadding) }
                        LastTimeRow(entry: entry)
                    }
                }
            }
            .background(Color.hubSecondaryGroupedBackground, in: .rect(cornerRadius: Radius.card, style: .continuous))
        }
    }
}

private struct LastTimeRow: View {
    let entry: ExerciseHistory.Entry

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: Spacing.m) {
                text
                Spacer(minLength: Spacing.s)
                pills
            }
            VStack(alignment: .leading, spacing: Spacing.s) {
                text
                pills
            }
        }
        .padding(.horizontal, Spacing.cardPadding)
        .padding(.vertical, Spacing.m)
        .accessibilityElement(children: .combine)
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Text(entry.day.map { Formatters.shortDay($0, withMonth: true) } ?? entry.session)
                .font(.hub.rowTitle.weight(.medium))
            let amount = [entry.reps, entry.load].filter { !$0.isEmpty }.joined(separator: " · ")
            if !amount.isEmpty {
                Text(amount)
                    .font(.hub.rowContext.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .strikethrough(!entry.done)
            }
        }
    }

    private var pills: some View {
        HStack(spacing: Spacing.xs) {
            ForEach(entry.efforts.compactMap { effort in effort.round.map { Effort(round: $0, rpe: effort.rpe, note: effort.note) } }, id: \.round) { effort in
                EffortPill(round: effort.round, rpe: effort.rpe, hasNote: !effort.note.isEmpty)
                    .accessibilityLabel(SportEffortWords.pill(effort))
            }
        }
        .fixedSize()
    }
}

/// The exercise's picture, 16:10: pinch or double-tap to look closer, let go to come back.
private struct ZoomableImage: View {
    let name: String
    let label: String
    @State private var zoom: CGFloat = 1
    @State private var anchor: UnitPoint = .center
    @GestureState private var pinch: CGFloat = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HubImage(name, contentMode: .fill, cornerRadius: Radius.card, accessibilityLabel: label)
            .aspectRatio(16 / 10, contentMode: .fit)
            .frame(maxHeight: SportMetrics.exerciseImageHeight)
            .frame(maxWidth: .infinity)
            .scaleEffect(min(max(zoom * pinch, 1), 4), anchor: anchor)
            .clipShape(.rect(cornerRadius: Radius.card, style: .continuous))
            .gesture(
                MagnifyGesture()
                    .updating($pinch) { value, state, _ in state = value.magnification }
                    .onChanged { anchor = $0.startAnchor }
                    .onEnded { _ in withAnimation(animation) { zoom = 1 } }
            )
            .onTapGesture(count: 2) {
                withAnimation(animation) { zoom = zoom > 1 ? 1 : 2.2 }
            }
            .accessibilityAddTraits(.isImage)
    }

    private var animation: Animation { HubMotion.adapted(HubMotion.spring, reduceMotion: reduceMotion) }
}
