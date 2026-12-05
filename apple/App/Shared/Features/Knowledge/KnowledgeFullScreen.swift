import HubCore
import HubDesign
import SwiftUI

/// Where the full-screen map stands (DESIGN §7.12.3). Kept in the screen's state only, so a
/// new launch, or a new visit of the screen, starts with the panes.
enum KnowledgeFullScreen: Equatable {
    case off
    /// iPhone: the fiche sheet is going down; the cover comes up once it is gone, since one
    /// view presents one thing at a time.
    case waitingForSheet
    case on
    /// iPhone: the cover is going away; the panes are back once it is gone.
    case closing

    var isOn: Bool { self != .off }
}

#if os(iOS)
/// Carte over the whole display: no pane beside it, no bars, no tab bar, only the map and what
/// floats on it. Selecting a node shows its fiche in the same sheet as on iPhone, over the map,
/// without leaving full screen. It has a camera of its own, started at the panes' pose and
/// handed back on leaving, so the map under the cover never writes this one's viewport.
struct KnowledgeFullScreenMap: View {
    let graph: KnowledgeGraph
    let camera: MapCamera
    @Binding var detent: KnowledgeScreen.SheetDetent
    let peekHeight: CGFloat
    /// The cover is on screen: the system did not drop the presentation.
    let appeared: () -> Void
    /// Called once the map has faded out and the fiche is down: the cover can go.
    let exit: () -> Void

    @Environment(KnowledgeStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isShown = false
    /// The map is in: the fiche may come up over it.
    @State private var isSettled = false
    @State private var isClosing = false

    var body: some View {
        GeometryReader { proxy in
            KnowledgeMapPane(
                graph: graph, camera: camera, bottomInset: sheetCover(height: proxy.size.height),
                fullScreen: MapControls.FullScreen(
                    isOn: true, enter: KnowledgeCopy.key("knowledge.map.full_screen"),
                    exit: KnowledgeCopy.key("knowledge.map.full_screen.exit"), toggle: close)
            ) { id in
                store.select(id, moveCamera: false)
                detent = .large
            }
        }
        .background(Color.hub.mapBackground.ignoresSafeArea())
        // The cover itself comes up without the system's slide: the map grows in from the panes
        // and fades, and only fades under Reduce Motion.
        .opacity(isShown ? 1 : 0)
        .scaleEffect(isShown || reduceMotion ? 1 : 0.97)
        .presentationBackground(.clear)
        .persistentSystemOverlays(.hidden)
        .accessibilityAction(.escape) { close() }
        .sheet(isPresented: sheetBinding, onDismiss: { if isClosing { exit() } }) {
            KnowledgeFicheSheet(detent: $detent, peekHeight: peekHeight)
        }
        .onAppear {
            appeared()
            withAnimation(HubMotion.adapted(.easeOut(duration: 0.22), reduceMotion: reduceMotion)) {
                isShown = true
            } completion: {
                isSettled = true
            }
        }
    }

    private var isSheetShown: Bool { store.selection != nil && isSettled && !isClosing }

    private var sheetBinding: Binding<Bool> {
        Binding {
            isSheetShown
        } set: { shown in
            if !shown, !isClosing { store.select(nil, moveCamera: false) }
        }
    }

    private func sheetCover(height: CGFloat) -> CGFloat {
        guard store.selection != nil else { return 0 }
        return detent == .peek ? peekHeight : height / 2
    }

    /// Fades the map out and lowers the fiche, then lets the cover go: the cover never leaves
    /// while its own sheet is still moving.
    private func close() {
        guard !isClosing else { return }
        let waitsForSheet = isSheetShown
        isClosing = true
        withAnimation(HubMotion.adapted(.easeIn(duration: 0.16), reduceMotion: reduceMotion)) {
            isShown = false
        } completion: {
            if !waitsForSheet { exit() }
        }
    }
}

/// The fiche over the map (iPhone, the folded Duo, and the map in full screen): peek, medium and
/// large, the map still usable behind the first two.
struct KnowledgeFicheSheet: View {
    @Binding var detent: KnowledgeScreen.SheetDetent
    let peekHeight: CGFloat

    @Environment(KnowledgeStore.self) private var store

    var body: some View {
        ScrollView {
            if let id = store.selection {
                NoteDetailView(id: id, isPeek: detent == .peek)
                    .padding(.horizontal, Spacing.screenMargin)
                    .padding(.top, Spacing.xl)
                    .padding(.bottom, Spacing.l)
                    .id(id)
                    .transition(.opacity)
            }
        }
        .scrollDisabled(detent == .peek)
        .animation(.easeInOut(duration: 0.15), value: store.selection)
        .presentationDetents([peekDetent, .medium, .large], selection: presentationDetent)
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        .presentationContentInteraction(.scrolls)
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.hubBackground)
        .presentationPlacement(.trailing)
    }

    private var peekDetent: PresentationDetent { .height(peekHeight) }

    private var presentationDetent: Binding<PresentationDetent> {
        Binding {
            switch detent {
            case .peek: peekDetent
            case .medium: .medium
            case .large: .large
            }
        } set: { value in
            detent = value == .large ? .large : (value == .medium ? .medium : .peek)
        }
    }
}
#endif
