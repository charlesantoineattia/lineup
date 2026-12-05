import HubCore
import SwiftUI

/// The buttons on the map (DESIGN §7.12.6): on iPhone round glass buttons stacked
/// bottom-trailing, "Vue d'ensemble" above "Plein écran"; on the Mac zoom in, zoom out, Vue
/// d'ensemble and the full-map toggle, 28 pt each, in one capsule.
public struct MapControls: View {
    public struct Labels: Sendable {
        public var overview: String
        public var zoomIn: String
        public var zoomOut: String

        public init(overview: String, zoomIn: String, zoomOut: String) {
            self.overview = overview
            self.zoomIn = zoomIn
            self.zoomOut = zoomOut
        }
    }

    /// The map taking the whole display, and back.
    public struct FullScreen {
        public var isOn: Bool
        public var enter: String
        public var exit: String
        public var toggle: @MainActor () -> Void

        public init(isOn: Bool, enter: String, exit: String, toggle: @escaping @MainActor () -> Void) {
            self.isOn = isOn
            self.enter = enter
            self.exit = exit
            self.toggle = toggle
        }

        public var title: String { isOn ? exit : enter }
        public var symbol: String { isOn ? KnowledgeSymbols.exitFullScreen : KnowledgeSymbols.fullScreen }
    }

    let labels: Labels
    let fullScreen: FullScreen?
    let overview: @MainActor () -> Void
    let zoomIn: @MainActor () -> Void
    let zoomOut: @MainActor () -> Void
    @Environment(\.self) private var environment

    public init(
        labels: Labels, fullScreen: FullScreen? = nil, overview: @escaping @MainActor () -> Void,
        zoomIn: @escaping @MainActor () -> Void, zoomOut: @escaping @MainActor () -> Void
    ) {
        self.labels = labels
        self.fullScreen = fullScreen
        self.overview = overview
        self.zoomIn = zoomIn
        self.zoomOut = zoomOut
    }

    public var body: some View {
        #if os(macOS)
        HStack(spacing: 0) {
            button(labels.zoomIn, symbol: "plus", action: zoomIn)
                .keyboardShortcut("+", modifiers: .command)
            Divider().frame(height: 16)
            button(labels.zoomOut, symbol: "minus", action: zoomOut)
                .keyboardShortcut("-", modifiers: .command)
            Divider().frame(height: 16)
            button(labels.overview, symbol: KnowledgeSymbols.overview, action: overview)
                .keyboardShortcut("0", modifiers: .command)
            if let fullScreen {
                Divider().frame(height: 16)
                button(fullScreen.title, symbol: fullScreen.symbol, action: fullScreen.toggle)
            }
        }
        .padding(.horizontal, Spacing.xxs)
        .background(Color.hub.mapBackground.opacity(0.7), in: .capsule)
        .glassEffect(.regular, in: .capsule)
        #else
        GlassEffectContainer(spacing: Spacing.s) {
            VStack(spacing: Spacing.s) {
                roundButton(labels.overview, symbol: KnowledgeSymbols.overview, action: overview)
                if let fullScreen {
                    roundButton(fullScreen.title, symbol: fullScreen.symbol, action: fullScreen.toggle)
                        .keyboardShortcut(fullScreen.isOn ? .cancelAction : nil)
                }
            }
        }
        #endif
    }

    #if os(macOS)
    private func button(_ title: String, symbol: String, action: @escaping @MainActor () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .labelStyle(.iconOnly)
                .font(.body.weight(.medium))
                .foregroundStyle(MapInk.primary(in: environment))
                .frame(width: MapMetrics.button, height: MapMetrics.button)
                .contentShape(.rect)
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
    }
    #else
    private func roundButton(_ title: String, symbol: String, action: @escaping @MainActor () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .labelStyle(.iconOnly)
                .font(.body.weight(.semibold))
                .frame(width: MapMetrics.button, height: MapMetrics.button)
                .contentShape(.circle)
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(title)
    }
    #endif
}

/// The text colour of what floats on the map. Glass takes its content's look from what it
/// samples behind; over the map that is the map's own colour, so the ink is the window scheme's
/// label colour, fixed, and never flips to the other appearance.
enum MapInk {
    static func primary(in environment: EnvironmentValues) -> Color {
        Color(Color.primary.resolvedForDrawing(in: environment))
    }
}

/// The "Couleur" menu in the map's bottom-leading corner, which is also the legend: a swatch,
/// a word and a count per colour (DESIGN §7.12.5).
public struct MapLegend: View {
    public struct Entry: Identifiable, Sendable {
        public var id: String
        public var word: String
        public var symbol: String
        public var color: Color
        public var count: Int

        public init(id: String, word: String, symbol: String, color: Color, count: Int) {
            self.id = id
            self.word = word
            self.symbol = symbol
            self.color = color
            self.count = count
        }
    }

    let title: String
    let entries: [Entry]
    let modeTitle: (KBColorMode) -> String
    @Binding var mode: KBColorMode
    @Environment(\.self) private var environment

    public init(title: String, entries: [Entry], mode: Binding<KBColorMode>, modeTitle: @escaping (KBColorMode) -> String) {
        self.title = title
        self.entries = entries
        self.modeTitle = modeTitle
        _mode = mode
    }

    public var body: some View {
        Menu {
            Picker(title, selection: $mode) {
                ForEach(KBColorMode.allCases, id: \.self) { mode in Text(modeTitle(mode)).tag(mode) }
            }
            .pickerStyle(.inline)
            Section {
                ForEach(entries) { entry in
                    Label {
                        Text("\(entry.word)  \(entry.count)")
                    } icon: {
                        Image(systemName: entry.symbol).foregroundStyle(entry.color)
                    }
                }
            }
        } label: {
            HStack(spacing: Spacing.xs) {
                HStack(spacing: -3) {
                    ForEach(entries.prefix(6)) { entry in
                        Circle()
                            .fill(entry.color)
                            .frame(width: 10, height: 10)
                            .overlay { Circle().strokeBorder(Color.hub.mapBackground, lineWidth: 1.5) }
                    }
                }
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(MapInk.primary(in: environment))
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(MapInk.primary(in: environment).opacity(0.6))
            }
            .padding(.horizontal, Spacing.m)
            .frame(minHeight: MapMetrics.button)
            .contentShape(.capsule)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        #if os(macOS)
        .background(Color.hub.mapBackground.opacity(0.7), in: .capsule)
        #endif
        .glassEffect(.regular.interactive(), in: .capsule)
        .fixedSize()
    }
}
