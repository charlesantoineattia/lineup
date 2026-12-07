// Debug only: the Release app links this package too, and the App Store build must not carry
// the `dlsym` lookup below.
#if os(macOS) && DEBUG
import AppKit
import HubDesign
import SwiftUI

/// Renders a SwiftUI view to PNG data without the screen recording permission, for the Mac
/// screenshots of ARCHITECTURE §9.4. Two routes:
/// - `.imageRenderer`: SwiftUI's own drawing; fast, but AppKit-backed controls (lists, split
///   views, toolbars) can come out blank.
/// - `.hostingWindow`: the view in a titled window with a unified toolbar, placed off every
///   screen, and read back from the window server, title bar and toolbar included. The
///   window server composites the glass and vibrant layers (sidebar, toolbar segments) that
///   `cacheDisplay(in:to:)` leaves blank, and an app may always read its own windows.
@MainActor
public enum MacSnapshot {
    public enum Route: Sendable {
        case imageRenderer
        case hostingWindow
    }

    public enum Failure: Error, CustomStringConvertible {
        case windowNotKey
        case compositorUnavailable
        case noImage

        public var description: String {
            switch self {
            case .windowNotKey: "the snapshot window did not become key: controls would draw as in a background window"
            case .compositorUnavailable: "the window server image is unavailable: glass and vibrant layers would come out blank"
            case .noImage: "the window gave no image"
            }
        }
    }

    /// What the last `.hostingWindow` capture could check about its window.
    public struct WindowState: Sendable, Equatable {
        public var isKey: Bool
        public var appIsActive: Bool
    }

    public private(set) static var lastWindowState: WindowState?

    /// - Parameters:
    ///   - settle: how long the run loop turns before the capture, so lists, split views,
    ///     scrolls to an anchor and scripted demos have happened.
    ///   - requireKeyWindow: throw `Failure.windowNotKey` rather than return a picture of a
    ///     background window. An unattended run cannot activate the app while another app is
    ///     frontmost (cooperative activation), so the window is never key there and the
    ///     pictures show a background window (ARCHITECTURE §9.4); pass `true` where someone is
    ///     at the Mac and the active look is what is being checked.
    public static func png(
        of view: some View,
        size: CGSize = CGSize(width: 1280, height: 800),
        colorScheme: ColorScheme,
        scale: CGFloat = 2,
        settle: TimeInterval = 1.2,
        requireKeyWindow: Bool = false,
        route: Route = .hostingWindow
    ) throws -> Data {
        let framed = view
            .frame(width: size.width, height: size.height)
            .environment(\.colorScheme, colorScheme)
        switch route {
        case .imageRenderer:
            let renderer = ImageRenderer(content: framed.background(Color(nsColor: .windowBackgroundColor)))
            renderer.scale = scale
            renderer.proposedSize = ProposedViewSize(size)
            guard let image = renderer.cgImage,
                  let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
            else { throw Failure.noImage }
            return data
        case .hostingWindow:
            return try hostedPNG(of: framed, size: size, colorScheme: colorScheme, scale: scale, settle: settle, requireKeyWindow: requireKeyWindow)
        }
    }

    private static func hostedPNG(
        of view: some View,
        size: CGSize,
        colorScheme: ColorScheme,
        scale: CGFloat,
        settle: TimeInterval,
        requireKeyWindow: Bool
    ) throws -> Data {
        guard let windowImage = WindowServerImage.load() else { throw Failure.compositorUnavailable }
        let app = NSApplication.shared
        if app.activationPolicy() != .regular { app.setActivationPolicy(.regular) }
        app.activate()

        let frame = CGRect(origin: offscreenOrigin(for: size), size: size)
        let window = SnapshotWindow(
            contentRect: frame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.toolbarStyle = .unified
        window.titleVisibility = .hidden
        window.appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
        window.backgroundColor = .windowBackgroundColor
        window.animationBehavior = .none
        let host = NSHostingView(rootView: view)
        host.sceneBridgingOptions = [.toolbars, .title]
        window.contentView = host
        window.setFrame(frame, display: false)
        window.makeKeyAndOrderFront(nil)
        window.makeMain()
        defer {
            window.orderOut(nil)
            window.close()
        }

        let end = Date().addingTimeInterval(settle)
        while Date() < end {
            host.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        }
        window.displayIfNeeded()
        CATransaction.flush()
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        let state = WindowState(isKey: window.isKeyWindow, appIsActive: app.isActive)
        lastWindowState = state
        if requireKeyWindow, !state.isKey { throw Failure.windowNotKey }

        guard let image = windowImage(UInt32(window.windowNumber)) else { throw Failure.noImage }
        let flattened = flatten(image, on: window.appearance, pixels: CGSize(width: size.width * scale, height: size.height * scale))
        guard let data = flattened.representation(using: .png, properties: [:]) else { throw Failure.noImage }
        return data
    }

    /// Below and left of every screen, so the window is ordered in (and can be key) unseen.
    private static func offscreenOrigin(for size: CGSize) -> CGPoint {
        let union = NSScreen.screens.reduce(CGRect.null) { $0.union($1.frame) }
        let base = union.isNull ? .zero : union.origin
        return CGPoint(x: base.x - size.width - 4000, y: base.y - size.height - 4000)
    }

    /// The window image has transparent rounded corners and the window's backing scale; the
    /// PNG is opaque and always `size × scale` pixels.
    private static func flatten(_ image: CGImage, on appearance: NSAppearance?, pixels: CGSize) -> NSBitmapImageRep {
        let output = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(pixels.width),
            pixelsHigh: Int(pixels.height),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: output)
        NSGraphicsContext.current?.imageInterpolation = .high
        let rect = CGRect(origin: .zero, size: pixels)
        (appearance ?? NSAppearance.currentDrawing()).performAsCurrentDrawingAppearance {
            NSColor.windowBackgroundColor.setFill()
            rect.fill()
        }
        NSGraphicsContext.current?.cgContext.draw(image, in: rect)
        NSGraphicsContext.restoreGraphicsState()
        return output
    }
}

/// `CGWindowListCreateImage` for one window of this process. The Swift overlay marks it
/// unavailable since macOS 15 in favour of ScreenCaptureKit, which needs the screen recording
/// permission even for the caller's own windows; the C symbol is still exported and needs none
/// for them.
private enum WindowServerImage {
    private typealias Function = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?

    static func load() -> ((UInt32) -> CGImage?)? {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
        let function = unsafeBitCast(symbol, to: Function.self)
        let includingWindow: UInt32 = 1 << 3
        let boundsIgnoreFraming: UInt32 = 1 << 0
        return { windowID in
            function(.null, includingWindow, windowID, boundsIgnoreFraming)?.takeRetainedValue()
        }
    }
}

/// A window that stays where it is put, off-screen, instead of being pulled back onto a screen.
private final class SnapshotWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}
#endif
