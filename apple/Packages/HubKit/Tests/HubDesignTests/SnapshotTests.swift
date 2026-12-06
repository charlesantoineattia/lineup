import AppKit
import HubDesign
import HubDesignGallery
import SwiftUI
import Testing

/// Renders the gallery with `MacSnapshot`. Set `HUB_SNAPSHOT_DIR` to also write the PNG files.
@Suite("Mac snapshots", .serialized)
@MainActor
struct SnapshotTests {
    init() {
        _ = NSApplication.shared
    }

    @Test("Both routes render a picture of the requested size", arguments: [MacSnapshot.Route.imageRenderer, .hostingWindow])
    func routes(_ route: MacSnapshot.Route) throws {
        let data = try MacSnapshot.png(of: StatusGlyph(.attention).padding(), size: CGSize(width: 120, height: 80), colorScheme: .light, settle: 0.3, route: route)
        let image = try #require(NSBitmapImageRep(data: data))
        #expect(image.pixelsWide == 240)
        #expect(image.pixelsHigh == 160)
    }

    @Test("Every gallery page renders in light and dark", arguments: GallerySection.allCases)
    func gallery(_ section: GallerySection) throws {
        for scheme in [ColorScheme.light, .dark] {
            let data = try MacSnapshot.png(of: ComponentGallery(initial: section), colorScheme: scheme)
            #expect(data.count > 10_000)
            if let directory = ProcessInfo.processInfo.environment["HUB_SNAPSHOT_DIR"] {
                let name = "gallery-\(section.rawValue)-mac-\(scheme == .dark ? "dark" : "light").png"
                try data.write(to: URL(filePath: directory).appending(path: name))
            }
        }
    }
}
