import HubCore
import HubDesign
import SwiftUI

/// Minuteurs (DESIGN §7.8): the timers that ring, then the ones counting (soonest first, paused
/// after), and a row of common durations for a free timer. A sheet on iPhone, a sidebar entry on
/// the Mac.
struct TimersBoardView: View {
    @Environment(TimerEngine.self) private var engine
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let presets = [60, 180, 300, 600, 900, 1800]

    var body: some View {
        let now = Date.now
        let ringing = engine.board.ringing
        let running = engine.board.running(at: now)
        List {
            if !ringing.isEmpty {
                Section {
                    ForEach(ringing) { TimerRow(timer: $0) }
                } header: {
                    Label(TimersCopy.ringingSection, systemImage: "bell.fill")
                        .foregroundStyle(Color.hub.timerAlarm)
                        .hubSectionHeaderStyle()
                }
            }
            if !running.isEmpty {
                Section {
                    ForEach(running) { TimerRow(timer: $0) }
                } header: {
                    Text(TimersCopy.runningSection).hubSectionHeaderStyle()
                }
            }
            if ringing.isEmpty && running.isEmpty {
                Section {
                    EmptyState(TimersCopy.empty, detail: TimersCopy.emptyDetail, symbol: "timer")
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
            }
            Section {
                FlowLayout(spacing: Spacing.s, lineSpacing: Spacing.s) {
                    ForEach(Self.presets, id: \.self) { seconds in
                        PresetButton(seconds: seconds) { startFree(seconds) }
                    }
                }
                .padding(.vertical, Spacing.xs)
                NavigationLink(value: TimersRoute.new) {
                    Label(TimersCopy.otherDuration, systemImage: "plus.circle")
                }
            } header: {
                Text(TimersCopy.quickSection).hubSectionHeaderStyle()
            }
        }
        .animation(HubMotion.adapted(HubMotion.rowClear, reduceMotion: reduceMotion), value: engine.board.timers.map(\.key))
        .navigationTitle(TimersCopy.title)
        #if os(iOS)
            .listStyle(.insetGrouped)
            .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            #if os(iOS)
            ToolbarItem(placement: .cancellationAction) {
                Button(CommonCopy.close, systemImage: "xmark") { dismiss() }
            }
            #endif
            ToolbarItem(placement: .primaryAction) {
                NavigationLink(value: TimersRoute.new) {
                    Label(TimersCopy.newTimer, systemImage: "plus")
                }
            }
        }
        .navigationDestination(for: TimersRoute.self) { route in
            if route == .new { NewTimerView(isRoot: false) }
        }
    }

    private func startFree(_ seconds: Int) {
        engine.start(key: KitchenTimer.freeKey(), label: TimersCopy.defaultLabel(seconds: seconds), guide: "", seconds: TimeInterval(seconds))
    }
}

/// A common duration as a capsule: one tap starts a free timer.
struct PresetButton: View {
    let seconds: Int
    let action: @MainActor () -> Void

    var body: some View {
        Button(action: action) {
            Text(Formatters.duration(seconds))
                .font(.hub.number(.subheadline, weight: .semibold))
                .padding(.horizontal, Spacing.m)
                .frame(minHeight: HubSize.touchTarget - 8)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .tint(Color.hub.tint)
        .accessibilityLabel(TimersCopy.buttonSpoken(seconds: seconds, label: TimersCopy.freeTimer))
    }
}

#Preview("Minuteurs") {
    let model = AppModel.preview()
    model.timers.seedDemo()
    return NavigationStack { TimersBoardView() }
        .previewEnvironment(model)
}
