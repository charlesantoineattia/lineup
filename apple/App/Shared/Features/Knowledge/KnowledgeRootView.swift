import HubCore
import HubDesign
import SwiftUI

/// Savoir: Carte, Liste and the fiche (DESIGN §7.12).
struct KnowledgeRootView: View {
    let route: KnowledgeRoute

    var body: some View {
        switch route {
        case .home(let space):
            KnowledgeScreen(presetSpace: space)
        case .note(let id):
            KnowledgeNoteSheet(id: id)
        }
    }
}

/// `hub://note/<id>` opened from elsewhere: the fiche on its own, with "Voir sur la carte"
/// (the route is a sheet, `Route.swift`). "Voir sur la carte" opens Savoir with the fiche
/// selected and asks for the fly-to again, so the map lands on it once it has placed its camera.
struct KnowledgeNoteSheet: View {
    let id: String

    @Environment(KnowledgeStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        ScrollView {
            NoteDetailView(id: store.selection ?? id) {
                let shown = store.selection ?? id
                router.dismiss()
                router.open(.knowledge(.home(space: nil)))
                store.select(shown)
            }
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.vertical, Spacing.l)
        }
        .background(Color.hubGroupedBackground)
        .navigationTitle(KnowledgeCopy.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task {
            if store.graph == nil { await store.refresh() }
            store.select(id)
        }
    }
}

#Preview {
    NavigationStack { KnowledgeRootView(route: .home(space: nil)) }
        .previewEnvironment()
}
