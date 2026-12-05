import HubDesign
import SwiftUI

/// The pages of the component gallery. The gallery is a developer tool: its own chrome is in
/// English, the components inside it speak French as they ship.
public enum GallerySection: String, CaseIterable, Identifiable, Hashable, Sendable {
    case brand, colors, type, layout, rows, controls, feedback, markdown, images, copy

    public var id: String { rawValue }

    /// The groups a capture can open the page on (`-GalleryAnchor <name>`), in page order. The
    /// top of the page needs no anchor.
    public var anchors: [String] {
        switch self {
        case .brand: ["mark", "principles"]
        case .colors: ["status", "phases", "domains", "effort", "gauges", "timers"]
        case .type: ["numbers"]
        case .layout: ["radius", "elevation", "sizes"]
        #if os(macOS)
        case .rows: ["waiting", "reminders", "sessions"]
        #else
        case .rows: ["waiting", "reminders", "sessions", "compact"]
        #endif
        case .controls: ["glyphs", "chips", "freshness", "checkbox"]
        case .feedback: ["toast", "empty", "skeleton", "duo"]
        case .markdown: ["blocks", "third-party"]
        case .images: ["thumbnails"]
        case .copy: ["ages", "common"]
        }
    }

    var title: String {
        switch self {
        case .brand: "Identity"
        case .colors: "Colour"
        case .type: "Typography"
        case .layout: "Spacing and shape"
        case .rows: "Item rows"
        case .controls: "Status and controls"
        case .feedback: "States and feedback"
        case .markdown: "Markdown"
        case .images: "Images"
        case .copy: "Shared copy"
        }
    }

    var summary: String {
        switch self {
        case .brand: "The line, the apex, the indigo"
        case .colors: "Tint, status, phases, domains, effort"
        case .type: "System text styles, rounded numbers, mono refs"
        case .layout: "4 pt grid, continuous corners, one shadow"
        case .rows: "One grammar for every item"
        case .controls: "Glyphs, markers, scope, chips, freshness"
        case .feedback: "Banners, empty, skeletons, undo toast"
        case .markdown: "Native blocks, code, wiki links"
        case .images: "Loading, loaded, failed"
        case .copy: "Common table and error copy"
        }
    }

    var symbol: String {
        switch self {
        case .brand: "water.waves"
        case .colors: "paintpalette"
        case .type: "textformat"
        case .layout: "square.grid.3x3"
        case .rows: "list.bullet.rectangle"
        case .controls: "switch.2"
        case .feedback: "bubble.left.and.exclamationmark.bubble.right"
        case .markdown: "doc.richtext"
        case .images: "photo.on.rectangle"
        case .copy: "character.bubble"
        }
    }

    var color: Color {
        switch self {
        case .brand: .hub.brandApex
        case .colors: .hub.tint
        case .type: .hub.domainGuides
        case .layout: .hub.domainRecipes
        case .rows: .hub.tint
        case .controls: .hub.domainMeals
        case .feedback: .hub.domainReminders
        case .markdown: .hub.domainHandoffs
        case .images: .hub.domainSport
        case .copy: .hub.domainGuides
        }
    }
}

/// How the gallery opens, from the launch arguments of a capture run.
public struct GalleryOptions: Sendable {
    /// Scripted states that nothing can tap from the command line.
    public enum Demo: String, Sendable {
        /// Opens rows, pushes a page inside its detail, then selects colours: the detail must
        /// show colours with nothing left pushed on top.
        case panes
        /// Stops after the push, to show what the first step looks like.
        case panesPushed = "panes-pushed"
        /// Presents an `inspectorSheet`.
        case inspector
        /// Shows a live toast that stays.
        case toast
    }

    public var section: GallerySection?
    public var anchor: String?
    public var scope: ScopeKind
    public var demo: Demo?

    public init(section: GallerySection? = nil, anchor: String? = nil, scope: ScopeKind = .pro, demo: Demo? = nil) {
        self.section = section
        self.anchor = anchor
        self.scope = scope
        self.demo = demo
    }

    /// `-GallerySection rows -GalleryAnchor compact -GalleryScope perso -GalleryDemo panes`.
    public static func launchArguments(_ defaults: UserDefaults = .standard) -> GalleryOptions {
        GalleryOptions(
            section: defaults.string(forKey: "GallerySection").flatMap(GallerySection.init(rawValue:)),
            anchor: defaults.string(forKey: "GalleryAnchor"),
            scope: defaults.string(forKey: "GalleryScope").flatMap(ScopeKind.init(rawValue:)) ?? .pro,
            demo: defaults.string(forKey: "GalleryDemo").flatMap(Demo.init(rawValue:))
        )
    }
}

extension EnvironmentValues {
    @Entry var galleryAnchor: String? = nil
    @Entry var galleryDemo: GalleryOptions.Demo? = nil
    @Entry var galleryToasts: ToastCenter? = nil
}

/// A page pushed inside a section's detail, to show what happens to it when another section
/// is selected.
struct GalleryPush: Hashable {
    let section: GallerySection
}

/// Every token and component of `HubDesign` on one screen per topic. It is itself built with
/// `AdaptivePanes` and the `ScopePicker` rule, so the gallery shows the Duo layouts too.
public struct ComponentGallery: View {
    @State private var selection: GallerySection?
    @State private var path = NavigationPath()
    @State private var scope: ScopeKind
    @State private var toasts = ToastCenter()
    private let options: GalleryOptions

    public init(initial: GallerySection? = nil, options: GalleryOptions = GalleryOptions()) {
        let section = initial ?? options.section
        _selection = State(initialValue: section)
        _scope = State(initialValue: options.scope)
        self.options = GalleryOptions(section: section, anchor: options.anchor, scope: options.scope, demo: options.demo)
    }

    public var body: some View {
        content
            .undoToast(toasts)
            .environment(\.hubImageLoader, GallerySamples.imageLoader)
            .environment(\.galleryToasts, toasts)
            .environment(\.galleryAnchor, options.anchor)
            .environment(\.galleryDemo, options.demo)
            .tint(Color.hub.tint)
            .task { await runDemo() }
    }

    @ViewBuilder
    private var content: some View {
        #if os(macOS)
        NavigationSplitView {
            List(selection: $selection) {
                Section {
                    ForEach(GallerySection.allCases) { section in
                        Label {
                            Text(verbatim: section.title)
                        } icon: {
                            Image(systemName: section.symbol).foregroundStyle(section.color)
                        }
                        .tag(section)
                    }
                } header: {
                    GalleryMasthead(compact: true)
                }
            }
            .navigationSplitViewColumnWidth(HubSize.sidebarWidth + 20)
        } detail: {
            NavigationStack(path: $path) {
                if let selection {
                    GallerySectionView(section: selection)
                } else {
                    EmptyState.nothingSelected
                }
            }
            .id(selection)
        }
        .onChange(of: selection) { _, _ in path = NavigationPath() }
        .toolbar {
            ToolbarItem(placement: .principal) {
                ScopePicker(selection: $scope, hiddenAttention: [.perso: 2])
            }
            ToolbarItem(placement: .primaryAction) {
                Button {} label: { Label(String("Nouveau"), systemImage: "plus") }
            }
        }
        #else
        AdaptivePanes(selection: $selection, path: $path) {
            GalleryIndex(scope: $scope)
        } detail: { section in
            GallerySectionView(section: section)
        }
        #endif
    }

    private func runDemo() async {
        switch options.demo {
        case .panes, .panesPushed:
            selection = .rows
            try? await Task.sleep(for: .seconds(2))
            path.append(GalleryPush(section: .rows))
            guard options.demo == .panes else { return }
            try? await Task.sleep(for: .seconds(2))
            selection = .colors
        case .toast:
            try? await Task.sleep(for: .seconds(1))
            toasts.show(ToastItem("Rappel terminé", symbol: "checkmark", symbolColor: .hub.statusOk, duration: 3600, action: {}))
        case .inspector, nil:
            break
        }
    }
}

#if os(iOS)
struct GalleryIndex: View {
    @Binding var scope: ScopeKind

    var body: some View {
        List {
            Section {
                GalleryMasthead(compact: false)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
            Section {
                ForEach(GallerySection.allCases) { section in
                    PaneLink(value: section) {
                        ItemRow(section.title, leading: .symbol(section.symbol, section.color), context: [.text(section.summary)])
                    }
                }
            } header: {
                Text(verbatim: "Tokens and components").hubSectionHeaderStyle()
            }
        }
        .listStyle(.insetGrouped)
        .persoWash(scope == .perso)
        .navigationTitle(Text(verbatim: "Lineup"))
        .scopePicker($scope, hiddenAttention: [.perso: 2, .pro: 1])
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Label(String("Nouveau rappel"), systemImage: "bell")
                    Label(String("Photo du repas"), systemImage: "camera")
                } label: {
                    Label(String("Nouveau"), systemImage: "plus")
                }
            }
            ToolbarItem(placement: .secondaryAction) {
                Button {} label: { Label(String("Réglages"), systemImage: "gearshape") }
            }
        }
    }
}
#endif

/// The header of the gallery: the mark on its tile, the name, the promise.
struct GalleryMasthead: View {
    let compact: Bool

    var body: some View {
        HStack(spacing: compact ? Spacing.s : Spacing.l) {
            LineupMark(style: .tile)
                .frame(width: compact ? 28 : 64, height: compact ? 28 : 64)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: "Lineup")
                    .font(compact ? .system(.headline, design: .rounded, weight: .bold) : .system(.title, design: .rounded, weight: .bold))
                    .foregroundStyle(.primary)
                    .textCase(nil)
                Text(verbatim: "Design system · HubDesign")
                    .font(compact ? .caption : .subheadline)
                    .foregroundStyle(.secondary)
                    .textCase(nil)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, compact ? Spacing.s : Spacing.l)
        .padding(.horizontal, compact ? 0 : Spacing.xs)
        .accessibilityElement(children: .combine)
    }
}

struct GallerySectionView: View {
    let section: GallerySection

    var body: some View {
        Group {
            switch section {
            case .brand: BrandPage()
            case .colors: ColorPage()
            case .type: TypePage()
            case .layout: LayoutPage()
            case .rows: RowsPage()
            case .controls: ControlsPage()
            case .feedback: FeedbackPage()
            case .markdown: MarkdownPage()
            case .images: ImagesPage()
            case .copy: CopyPage()
            }
        }
        .navigationTitle(Text(verbatim: section.title))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .navigationDestination(for: GalleryPush.self) { GalleryPushedPage(push: $0) }
        .toolbar {
            ToolbarItem(placement: .secondaryAction) {
                NavigationLink(value: GalleryPush(section: section)) {
                    Label(String("Inside"), systemImage: "arrow.forward.square")
                }
            }
        }
    }
}

struct GalleryPushedPage: View {
    let push: GalleryPush

    var body: some View {
        EmptyState(
            "Une page poussée dans « \(push.section.title) ».",
            detail: "Choisir une autre section la remplace : rien ne reste empilé au-dessus.",
            symbol: "square.stack.3d.up",
            placement: .center
        )
        .navigationTitle(Text(verbatim: "Inside \(push.section.title)"))
    }
}

#Preview("Gallery") {
    ComponentGallery()
}

#Preview("Gallery dark") {
    ComponentGallery(initial: .rows)
        .preferredColorScheme(.dark)
}
