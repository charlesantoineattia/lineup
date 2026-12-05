import Foundation
import Testing
@testable import HubDesign

@Suite("Measured width")
struct MeasuredWidthTests {
    @Test("Wide from the breakpoint, narrow again only 40 pt under it")
    func breakpointWithAGap() {
        var width = MeasuredWidth(wideFrom: 820)
        #expect(!width.isWide && width.value == 0)
        width = width.measured(626)
        #expect(!width.isWide)
        width = width.measured(890)
        #expect(width.isWide)
        width = width.measured(800)
        #expect(width.isWide)
        width = width.measured(779)
        #expect(!width.isWide)
        width = width.measured(810)
        #expect(!width.isWide)
    }

    @Test("The height never takes part: only the width is measured, in whole points")
    func roundsToWholePoints() {
        let width = MeasuredWidth(wideFrom: 700).measured(699.6)
        #expect(width.value == 700)
        #expect(width.isWide)
        #expect(width.measured(699.6) == width)
    }

    @Test("Without a breakpoint the value alone is read")
    func valueOnly() {
        let width = MeasuredWidth().measured(1_400)
        #expect(width.value == 1_400)
        #expect(!width.isWide)
    }

    @Test("A narrow-below above the breakpoint is clamped to it")
    func clampsTheGap() {
        let width = MeasuredWidth(wideFrom: 600, narrowBelow: 650)
        #expect(width.narrowBelow == 600)
    }
}

/// A screen that sets its own state from `onGeometryChange` can loop until the system kills the
/// app (the unfolded Duo freezes of #147 and of the food journal). Screens measure themselves
/// through `measuresWidth(_:)`; the sites listed here measure something that does not change
/// their own layout.
@Suite("Layout loops guard")
struct LayoutLoopsGuardTests {
    static let allowed: Set<String> = [
        // The helpers themselves: applied after the pass, with a gap and a flip limit.
        "Packages/HubKit/Sources/HubDesign/Duo/MeasuredWidth.swift",
        "Packages/HubKit/Sources/HubDesign/Duo/AdaptivePanes.swift",
        // The map camera's viewport, not a layout.
        "App/Shared/Features/Knowledge/KnowledgeMapPane.swift",
        // The bars around the handoff editor, which the editor's height leaves unchanged.
        "App/Shared/Features/Handoffs/HandoffEditor.swift",
        // The Live Activity board measures its previews for the log.
        "App/Shared/Services/LiveActivities/LiveActivityBoard.swift",
    ]

    @Test("No screen reads its own size with onGeometryChange")
    func noScreenMeasuresItself() throws {
        let apple = URL(filePath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        var offenders: [String] = []
        var scanned: Set<String> = []
        for folder in ["App", "Packages/HubKit/Sources", "Extensions"] {
            let root = apple.appending(path: folder)
            guard let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { continue }
            for case let file as URL in files where file.pathExtension == "swift" {
                let relative = String(file.path(percentEncoded: false).dropFirst(apple.path(percentEncoded: false).count))
                scanned.insert(relative)
                guard !Self.allowed.contains(relative) else { continue }
                let text = try String(contentsOf: file, encoding: .utf8)
                if text.contains(".onGeometryChange(") || text.contains(" onGeometryChange(") {
                    offenders.append(relative)
                }
            }
        }
        #expect(scanned.contains("App/Shared/Features/Meals/MealsDayScreen.swift"))
        #expect(scanned.isSuperset(of: Self.allowed), "An allowed file moved: \(Self.allowed.subtracting(scanned).sorted())")
        #expect(offenders.isEmpty, "Use measuresWidth(_:) instead of onGeometryChange in: \(offenders.sorted())")
    }
}
