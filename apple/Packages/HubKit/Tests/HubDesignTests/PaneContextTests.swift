import SwiftUI
import Testing
@testable import HubDesign

@Suite("A pane row opens beside its list only when its value lands in the detail")
@MainActor
struct PaneContextTests {
    enum Value: Hashable, Sendable {
        case list(String)
        case item(String)

        var isList: Bool {
            if case .list = self { return true }
            return false
        }
    }

    final class Box {
        var path: [Value] = []
    }

    private func binding(_ box: Box) -> Binding<[Value]> {
        Binding { box.path } set: { box.path = $0 }
    }

    @Test("Split, a list value slides in the same pane and keeps its chevron")
    func listValuePushes() {
        let box = Box()
        let context = PaneContext.level(-1, of: binding(box), isSplit: true, isDetailPane: false, isList: \.isList)
        #expect(!context.opensBeside(Value.list("prs")))
        #expect(context.opensBeside(Value.item("pr")))
        context.select(Value.list("prs"))
        #expect(box.path == [.list("prs")])
        #expect(!context.isSelected(Value.list("prs")), "a list never highlights as the detail")
    }

    @Test("Single, nothing opens beside")
    func singlePushes() {
        let box = Box()
        let context = PaneContext.level(-1, of: binding(box), isSplit: false, isDetailPane: false, isList: \.isList)
        #expect(!context.opensBeside(Value.item("pr")))
    }

    @Test("Without a list rule every value lands beside a split list")
    func everyValueBeside() {
        let context = PaneContext(isSplit: true, selected: AnyHashable(Value.item("a")), open: nil)
        #expect(context.opensBeside(Value.list("prs")))
        #expect(context.isSelected(Value.item("a")))
    }
}
