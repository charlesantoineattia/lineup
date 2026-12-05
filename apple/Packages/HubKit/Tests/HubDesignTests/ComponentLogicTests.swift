import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import HubDesign

@Suite("Undo toast keeps every pending write", .serialized)
@MainActor
struct ToastCenterTests {
    final class Log {
        var sent: [String] = []
        var undone: [String] = []
    }

    private func item(_ name: String, _ log: Log, duration: TimeInterval = 5) -> ToastItem {
        ToastItem(name, duration: duration, action: { log.undone.append(name) }, onExpire: { log.sent.append(name) })
    }

    @Test("A write is sent when its toast expires")
    func expires() async throws {
        let log = Log()
        let center = ToastCenter(announces: false)
        center.show(item("first", log, duration: 0.05))
        try await Task.sleep(for: .milliseconds(400))
        #expect(log.sent == ["first"])
        #expect(center.current == nil)
    }

    @Test("A toast replaced within its 5 s still sends its write")
    func replaced() {
        let log = Log()
        let center = ToastCenter(announces: false)
        center.show(item("first", log))
        center.show(item("second", log))
        #expect(log.sent == ["first"])
        #expect(center.current?.message == "second")
    }

    @Test("Undo drops the write and nothing is sent later")
    func undo() async throws {
        let log = Log()
        let center = ToastCenter(announces: false)
        center.show(item("first", log, duration: 0.05))
        center.performAction()
        try await Task.sleep(for: .milliseconds(300))
        #expect(log.undone == ["first"])
        #expect(log.sent.isEmpty)
    }

    @Test("Leaving the foreground or the screen commits the write once")
    func commitOnLeave() async throws {
        let log = Log()
        let center = ToastCenter(announces: false)
        center.show(item("first", log, duration: 0.05))
        center.commit()
        center.commit()
        try await Task.sleep(for: .milliseconds(300))
        #expect(log.sent == ["first"])
    }
}

@Suite("Image cache")
struct ImageCacheTests {
    private func image(side: Int) -> CGImage {
        let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return context.makeImage()!
    }

    @Test("A thumbnail is not served to a larger view")
    func sizeAware() {
        let cache = HubImageCache()
        cache.store(image(side: 200), for: "dusk", maxPixelSize: 200)
        #expect(cache.image(for: "dusk", maxPixelSize: 200) != nil)
        #expect(cache.image(for: "dusk", maxPixelSize: 100) != nil)
        #expect(cache.image(for: "dusk", maxPixelSize: 1600) == nil)
    }

    @Test("The largest decode is kept and serves smaller requests")
    func keepsLargest() {
        let cache = HubImageCache()
        cache.store(image(side: 1600), for: "dusk", maxPixelSize: 1600)
        cache.store(image(side: 200), for: "dusk", maxPixelSize: 200)
        #expect(cache.image(for: "dusk", maxPixelSize: 1600)?.width == 1600)
    }

    @Test("A picture smaller than the limit is complete at any size")
    func complete() {
        let cache = HubImageCache()
        cache.store(image(side: 300), for: "small", maxPixelSize: 1600)
        #expect(cache.image(for: "small", maxPixelSize: 4000) != nil)
    }
}

@Suite("Row keys")
@MainActor
struct RowKeyTests {
    @Test("A typed letter finds the action bound to it, in either case")
    func matching() {
        let actions = [
            ItemAction("Acquitter", symbol: "bell.slash", key: "a") {},
            ItemAction("Mettre de côté", symbol: "moon", key: "p") {},
            ItemAction("Supprimer", symbol: "trash") {},
        ]
        #expect(ItemAction.matching("a", in: actions)?.title == "Acquitter")
        #expect(ItemAction.matching("P", in: actions)?.title == "Mettre de côté")
        #expect(ItemAction.matching("x", in: actions) == nil)
        #expect(ItemAction.matching("ap", in: actions) == nil)
    }
}
