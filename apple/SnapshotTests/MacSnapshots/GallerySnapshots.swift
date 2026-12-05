import HubDesign
import HubDesignGallery
import SwiftUI
import XCTest

/// Renders every page of the component gallery, and each of its groups, at 1280 × 800 pt,
/// scale 2, light and dark, and attaches each PNG as
/// `gallery-<page>[-<group>]-mac-<light|dark>.png` (ARCHITECTURE §9.4). A7 adds the app's
/// screens the same way, one line each.
@MainActor
final class GallerySnapshots: XCTestCase {
    func testGalleryPages() throws {
        for section in GallerySection.allCases {
            var seen: [Data: String] = [:]
            for anchor in [nil] + section.anchors.map(Optional.some) {
                let name = ["gallery", section.rawValue, anchor].compactMap { $0 }.joined(separator: "-")
                let pictures = try snapshot(ComponentGallery(options: GalleryOptions(section: section, anchor: anchor)), named: name)
                if let earlier = seen[pictures[0]] {
                    XCTFail("\(name) is the same picture as \(earlier): the anchor did not take effect")
                }
                seen[pictures[0]] = name
            }
        }
        try snapshot(ComponentGallery(options: GalleryOptions(section: .feedback, demo: .toast)), named: "gallery-toast-live", settle: 2.5)
        try snapshot(ComponentGallery(options: GalleryOptions(section: .feedback, anchor: "duo", demo: .inspector)), named: "gallery-inspector", settle: 2.5)
    }

    @discardableResult
    private func snapshot(_ view: some View, named name: String, settle: TimeInterval = 1.2) throws -> [Data] {
        try [ColorScheme.light, .dark].map { scheme in
            let data = try MacSnapshot.png(of: view, colorScheme: scheme, settle: settle)
            let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
            attachment.name = "\(name)-mac-\(scheme == .dark ? "dark" : "light").png"
            attachment.lifetime = .keepAlways
            add(attachment)
            return data
        }
    }
}
