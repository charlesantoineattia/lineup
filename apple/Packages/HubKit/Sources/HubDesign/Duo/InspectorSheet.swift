import SwiftUI

extension View {
    /// A sheet that describes what is under it (the fiche of Savoir, the exercise sheet, the
    /// transcript outline, Minuteurs): medium and large detents, and the trailing placement, so
    /// on the open Duo it sits beside its subject (DESIGN §19.2 rule 8). An inspector on the Mac.
    public func inspectorSheet<Content: View>(
        isPresented: Binding<Bool>,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        #if os(iOS)
        sheet(isPresented: isPresented) {
            content()
                .presentationDetents([.medium, .large])
                .presentationPlacement(.trailing)
                .presentationContentInteraction(.scrolls)
        }
        #else
        inspector(isPresented: isPresented) {
            content().inspectorColumnWidth(min: 280, ideal: 340, max: 440)
        }
        #endif
    }

    /// The `item` variant of `inspectorSheet(isPresented:content:)`.
    public func inspectorSheet<Item: Identifiable, Content: View>(
        item: Binding<Item?>,
        @ViewBuilder content: @escaping (Item) -> Content
    ) -> some View {
        #if os(iOS)
        sheet(item: item) { value in
            content(value)
                .presentationDetents([.medium, .large])
                .presentationPlacement(.trailing)
                .presentationContentInteraction(.scrolls)
        }
        #else
        inspector(isPresented: Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } })) {
            if let value = item.wrappedValue {
                content(value).inspectorColumnWidth(min: 280, ideal: 340, max: 440)
            }
        }
        #endif
    }

    /// The warm wash under the large title of Perso root screens (DESIGN §2.3, `wash.perso`).
    /// Apply it to the screen's `List` or `ScrollView`; `base` is the screen's own background.
    public func persoWash(_ isOn: Bool = true, base: Color = .hubGroupedBackground) -> some View {
        scrollContentBackground(.hidden)
            .background {
                ZStack(alignment: .top) {
                    base
                    if isOn {
                        LinearGradient(colors: [Color.hub.washPerso, Color.hub.washPerso.opacity(0)], startPoint: .top, endPoint: .bottom)
                            .frame(height: HubSize.washHeight)
                    }
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
    }
}
