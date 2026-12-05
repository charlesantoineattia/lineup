#if DEBUG
    import Foundation
    import HubCore
    import HubDesign
    import HubIntents
    import SwiftUI

    /// Debug builds in mock mode: the Live Activity views laid out as the system lays them out,
    /// drawn by the app itself so the pictures carry the platform's own text sizes. Nothing can
    /// lock a simulator or open its Dynamic Island from the command line.
    /// `-HubMock 1 -HubLiveActivityBoard <page>`, pages in `LiveActivityBoard.Page`.
    ///
    /// Each Lock Screen card is cut at the system's 160 pt and labelled with the height its
    /// content asked for; the height is also written on stderr ("LA-BOARD …") for a script.
    struct LiveActivityBoard: View {
        enum Page: String, CaseIterable, Sendable {
            case workout1 = "workout-1", workout2 = "workout-2", workout3 = "workout-3", workout4 = "workout-4"
            case timers1 = "timers-1", timers2 = "timers-2", timers3 = "timers-3"
            case islandWorkout1 = "island-workout-1", islandWorkout2 = "island-workout-2"
            case islandTimers1 = "island-timers-1", islandTimers2 = "island-timers-2"
        }

        let page: Page
        var now: Date = .now

        static func requested(arguments: [String] = ProcessInfo.processInfo.arguments) -> Page? {
            guard let m = arguments.firstIndex(of: "-HubMock"), arguments.indices.contains(m + 1), arguments[m + 1] == "1",
                  let i = arguments.firstIndex(of: "-HubLiveActivityBoard"), arguments.indices.contains(i + 1)
            else { return nil }
            return Page(rawValue: arguments[i + 1])
        }

        var body: some View {
            GeometryReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(page.rawValue).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        content(width: proxy.size.width)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .background(BoardWallpaper().ignoresSafeArea())
        }

        @ViewBuilder
        private func content(width: CGFloat) -> some View {
            let lock = width - 28
            let island = min(width - 24, 400)
            let samples = LiveActivitySamples(now: now)
            switch page {
            case .workout1: workoutCards(["work-long", "rest", "reps-load"], samples, width: lock)
            case .workout2: workoutCards(["reps-side", "paused", "prepare"], samples, width: lock)
            case .workout3: workoutCards(["round-rest", "last", "stale"], samples, width: lock)
            case .workout4: workoutCards(["long-step", "finished", "stopped"], samples, width: lock)
            case .timers1: timerCards(["five", "ringing-others", "ringing-alone"], samples, width: lock)
            case .timers2: timerCards(["one-free", "ten-minutes", "one-hour"], samples, width: lock)
            case .timers3: timerCards(["paused-lead", "stale-ringing"], samples, width: lock)
            case .islandWorkout1:
                ForEach(["work-long", "reps-load", "paused"], id: \.self) { id in
                    workoutExpanded(id, samples, width: island)
                }
            case .islandWorkout2:
                ForEach(["finished", "stale"], id: \.self) { id in
                    workoutExpanded(id, samples, width: island)
                }
                ForEach(["work-long", "reps-load", "paused", "long-step", "finished"], id: \.self) { id in
                    let s = samples.workout(id)
                    CompactIsland(title: "compact · \(id)") {
                        WorkoutIslandRing(state: s.state, now: now)
                    } trailing: {
                        WorkoutIslandClock(state: s.state)
                    }
                }
                HStack(spacing: 12) {
                    Text(verbatim: "minimal").font(.caption).foregroundStyle(.secondary)
                    ForEach(["work-long", "rest", "finished", "stopped"], id: \.self) { id in
                        MinimalIsland { WorkoutIslandRing(state: samples.workout(id).state, now: now) }
                    }
                }
            case .islandTimers1:
                ForEach(["five", "ringing-others", "one-hour"], id: \.self) { id in
                    timersExpanded(id, samples, width: island)
                }
            case .islandTimers2:
                ForEach(["five", "ten-minutes", "one-hour", "ringing-others", "paused-lead"], id: \.self) { id in
                    let state = samples.timers(id)
                    CompactIsland(title: "compact · \(id)") {
                        TimersIslandRing(state: state, now: now)
                    } trailing: {
                        TimersIslandClock(state: state)
                    }
                }
                HStack(spacing: 12) {
                    Text(verbatim: "minimal").font(.caption).foregroundStyle(.secondary)
                    ForEach(["five", "ringing-others", "paused-lead"], id: \.self) { id in
                        MinimalIsland { TimersIslandRing(state: samples.timers(id), now: now) }
                    }
                }
                timersExpanded("ten-minutes", samples, width: island)
            }
        }

        private func workoutCards(_ ids: [String], _ samples: LiveActivitySamples, width: CGFloat) -> some View {
            ForEach(ids, id: \.self) { id in
                let s = samples.workout(id)
                LockCard(page: page.rawValue, title: id, width: width) {
                    WorkoutActivityView(attributes: s.attributes, state: s.state, isStale: s.isStale, now: now)
                }
            }
        }

        private func timerCards(_ ids: [String], _ samples: LiveActivitySamples, width: CGFloat) -> some View {
            ForEach(ids, id: \.self) { id in
                let state = samples.timers(id)
                LockCard(page: page.rawValue, title: id, width: width, tint: state.backgroundTint) {
                    TimersActivityView(state: state, now: now)
                }
            }
        }

        private func workoutExpanded(_ id: String, _ samples: LiveActivitySamples, width: CGFloat) -> some View {
            let s = samples.workout(id)
            return ExpandedIsland(page: page.rawValue, title: id, width: width) {
                WorkoutIslandExpanded.Leading(state: s.state, now: now)
            } center: {
                WorkoutIslandExpanded.Center(attributes: s.attributes, state: s.state, isStale: s.isStale)
            } trailing: {
                WorkoutIslandExpanded.Trailing(state: s.state)
            } bottom: {
                WorkoutIslandExpanded.Bottom(state: s.state, isStale: s.isStale)
            }
        }

        private func timersExpanded(_ id: String, _ samples: LiveActivitySamples, width: CGFloat) -> some View {
            let state = samples.timers(id)
            return ExpandedIsland(page: page.rawValue, title: id, width: width) {
                TimersIslandExpanded.Leading(state: state, now: now)
            } center: {
                TimersIslandExpanded.Center(state: state)
            } trailing: {
                TimersIslandExpanded.Trailing(state: state)
            } bottom: {
                TimersIslandExpanded.Bottom(state: state)
            }
        }
    }

    // MARK: - Samples

    /// Every state the two activities can be in, from the fixture programme and sample timers.
    struct LiveActivitySamples {
        struct Workout {
            var attributes: WorkoutActivityAttributes
            var state: WorkoutActivityAttributes.ContentState
            var isStale = false
        }

        let now: Date

        func workout(_ id: String) -> Workout {
            func demo(_ name: String) -> Workout {
                let s = LiveActivityDemo.workout(name, now: now)!
                return Workout(attributes: s.attributes, state: s.state)
            }
            var sample: Workout
            switch id {
            case "work-long":
                sample = demo("work")
                sample.state.exercise = "Développé épaules haltères"
                sample.state.amount = "40 s · 2 × 10 kg"
                sample.state.next = "Rowing haltère unilatéral"
            case "rest": sample = demo("rest")
            case "reps-load":
                sample = demo("reps")
                sample.state.amount = "16 kg"
            case "reps-side":
                sample = demo("reps")
                sample.state.exercise = "Fentes bulgares"
                sample.state.reps = "10 par côté"
                sample.state.amount = "2 × 8 kg"
            case "paused": sample = demo("paused")
            case "prepare":
                sample = demo("rest")
                sample.state.phase = .prepare
                sample.state.round = 1
                sample.state.position = 1
            case "round-rest":
                sample = demo("rest")
                sample.state.phase = .roundRest
                sample.state.stepSeconds = 90
                sample.state.stepStartedAt = now.addingTimeInterval(-30)
                sample.state.stepEndsAt = now.addingTimeInterval(60)
            case "last":
                sample = demo("work")
                sample.state.next = nil
                sample.state.round = 3
                sample.state.position = 14
            case "stale":
                sample = demo("work")
                sample.isStale = true
            case "long-step":
                sample = demo("work")
                sample.state.exercise = "Vélo"
                sample.state.amount = "12 min 30 s"
                sample.state.stepSeconds = 750
                sample.state.stepStartedAt = now.addingTimeInterval(-60)
                sample.state.stepEndsAt = now.addingTimeInterval(690)
            case "finished": sample = demo("finished")
            case "stopped":
                sample = demo("finished")
                sample.state = LiveActivityContent.finished(
                    sample.state, startedAt: now.addingTimeInterval(-12 * 60), at: now, stopped: true)
            default: sample = demo("work")
            }
            return sample
        }

        func timers(_ id: String) -> TimersActivityAttributes.ContentState {
            func timer(_ key: String, _ label: String, _ guide: String = "", total: TimeInterval, left: TimeInterval, paused: Bool = false) -> KitchenTimer {
                var timer = KitchenTimer(key: key, label: label, guide: guide, seconds: total, at: now.addingTimeInterval(left - total))
                if paused { timer.pause(at: now) }
                return timer
            }
            func state(_ timers: [KitchenTimer]) -> TimersActivityAttributes.ContentState {
                var board = TimerBoard(timers: timers)
                _ = board.tick(at: now)
                return LiveActivityContent.timers(board, at: now)!
            }
            switch id {
            case "five": return LiveActivityDemo.timers("timers", now: now)!
            case "ringing-others": return LiveActivityDemo.timers("timers-ringing", now: now)!
            case "ringing-alone":
                return state([timer("pates:2", "Cuisson des pâtes", "Pâtes au pesto", total: 9 * 60, left: 0)])
            case "one-free":
                return state([timer("free:a", "Œufs mollets", total: 6 * 60, left: 5 * 60 + 10)])
            case "ten-minutes":
                return state([
                    timer("pain:2", "Four", "Pain maison", total: 40 * 60, left: 31 * 60 + 4),
                    timer("pain:3", "Pousse", "Pain maison", total: 90 * 60, left: 58 * 60),
                ])
            case "one-hour":
                return state([
                    timer("pot:1", "Pot-au-feu", "Pot-au-feu", total: 3 * 3600, left: 3600 + 12 * 60 + 30),
                    timer("pot:2", "Légumes", "Pot-au-feu", total: 3 * 3600, left: 2 * 3600 + 5 * 60),
                    timer("free:t", "Thé", total: 300, left: 2 * 60 + 40, paused: true),
                ])
            case "paused-lead":
                return state([
                    timer("free:b", "Œufs", total: 6 * 60, left: 4 * 60, paused: true),
                    timer("free:c", "Riz", total: 12 * 60, left: 9 * 60, paused: true),
                ])
            case "stale-ringing":
                // The system marked it stale at its end while the app was suspended.
                let running = LiveActivityContent.timers(
                    TimerBoard(timers: [
                        timer("free:a", "Thé", total: 300, left: -2),
                        timer("risotto:5", "Parmesan", "Risotto aux champignons", total: 120, left: 95),
                    ]), at: now.addingTimeInterval(-10))!
                return running.shown(isStale: true, at: now)
            default: return LiveActivityDemo.timers("timers", now: now)!
            }
        }
    }

    // MARK: - Frames

    /// The Lock Screen's activity at `width`, cut at 160 pt, on the system's frosted platter.
    private struct LockCard<Content: View>: View {
        let page: String
        let title: String
        let width: CGFloat
        var tint: Color?
        @ViewBuilder let content: Content
        @State private var height: CGFloat = 0
        @Environment(\.colorScheme) private var scheme
        @Environment(\.dynamicTypeSize) private var typeSize

        var body: some View {
            VStack(alignment: .leading, spacing: 4) {
                BoardCaption(title: title, height: height)
                content
                    .frame(width: width)
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { new in
                        height = new
                        BoardLog.report(page: page, title: title, kind: "lock", height: new, typeSize: typeSize)
                    }
                    .frame(width: width, height: min(max(height, 64), ActivityBudget.maxHeight), alignment: .top)
                    .background {
                        RoundedRectangle(cornerRadius: 23.5, style: .continuous)
                            .fill(scheme == .dark ? Color(white: 0.16).opacity(0.92) : Color(white: 0.97).opacity(0.92))
                        if let tint {
                            RoundedRectangle(cornerRadius: 23.5, style: .continuous).fill(tint)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 23.5, style: .continuous))
            }
        }
    }

    /// The expanded island: black, the four regions where the system puts them, cut at 160 pt.
    private struct ExpandedIsland<Leading: View, Center: View, Trailing: View, Bottom: View>: View {
        let page: String
        let title: String
        let width: CGFloat
        @ViewBuilder let leading: Leading
        @ViewBuilder let center: Center
        @ViewBuilder let trailing: Trailing
        @ViewBuilder let bottom: Bottom
        @State private var height: CGFloat = 0
        @Environment(\.dynamicTypeSize) private var typeSize

        var body: some View {
            VStack(alignment: .leading, spacing: 4) {
                BoardCaption(title: "expanded · \(title)", height: height)
                VStack(spacing: 8) {
                    HStack(alignment: .center, spacing: 8) {
                        leading
                        center
                        trailing
                    }
                    bottom
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 16)
                .frame(width: width)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { new in
                    height = new
                    BoardLog.report(page: page, title: title, kind: "expanded", height: new, typeSize: typeSize)
                }
                .frame(width: width, height: min(height, ActivityBudget.maxHeight), alignment: .top)
                .background(.black, in: RoundedRectangle(cornerRadius: 44, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: 44, style: .continuous))
                .environment(\.colorScheme, .dark)
            }
        }
    }

    private struct CompactIsland<Leading: View, Trailing: View>: View {
        let title: String
        @ViewBuilder let leading: Leading
        @ViewBuilder let trailing: Trailing

        var body: some View {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 0) {
                    leading.frame(minWidth: 36, alignment: .leading)
                    Color.clear.frame(width: 126, height: 1)
                    trailing.frame(minWidth: 36, alignment: .trailing)
                }
                .padding(.horizontal, 12)
                .frame(height: 37)
                .background(.black, in: Capsule())
                .environment(\.colorScheme, .dark)
                .fixedSize()
            }
        }
    }

    private struct MinimalIsland<Content: View>: View {
        @ViewBuilder let content: Content

        var body: some View {
            content
                .frame(width: 37, height: 37)
                .background(.black, in: Circle())
                .environment(\.colorScheme, .dark)
        }
    }

    private struct BoardCaption: View {
        let title: String
        let height: CGFloat

        var body: some View {
            HStack(spacing: 6) {
                Text(title)
                Text(verbatim: "\(Int(height.rounded())) pt")
                    .foregroundStyle(height > ActivityBudget.maxHeight ? Color.red : Color.secondary)
                    .fontWeight(height > ActivityBudget.maxHeight ? .bold : .regular)
                if height > ActivityBudget.maxHeight {
                    Text(verbatim: "CUT").foregroundStyle(.red).fontWeight(.bold)
                }
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.secondary)
            .dynamicTypeSize(.large)
        }
    }

    private struct BoardWallpaper: View {
        @Environment(\.colorScheme) private var scheme

        var body: some View {
            LinearGradient(
                colors: scheme == .dark
                    ? [Color(red: 0.07, green: 0.08, blue: 0.16), Color(red: 0.16, green: 0.10, blue: 0.20)]
                    : [Color(red: 0.80, green: 0.84, blue: 0.95), Color(red: 0.93, green: 0.86, blue: 0.90)],
                startPoint: .top, endPoint: .bottom)
        }
    }

    @MainActor
    private enum BoardLog {
        static func report(page: String, title: String, kind: String, height: CGFloat, typeSize: DynamicTypeSize) {
            // Unbuffered, so a script reading the file sees it before the app is terminated.
            let line = "LA-BOARD page=\(page) \(kind)=\(title) size=\(typeSize) height=\(Int(height.rounded()))\(height > ActivityBudget.maxHeight ? " CUT" : "")\n"
            FileHandle.standardError.write(Data(line.utf8))
        }
    }
#endif
