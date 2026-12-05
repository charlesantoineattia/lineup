import AppKit
import HubAPI
import HubCore
import HubDesign
import HubDesignGallery
import SwiftUI
import XCTest

@testable import Lineup

/// The menu bar popover in each of its states, and the icon in each tone (DESIGN §11.5).
@MainActor
final class MenuBarExtraSnapshots: XCTestCase {
    private func controller(_ options: MockOptions = MockOptions(clock: .fixed(.now)), scope: Scope = .all) async -> MenuBarController {
        let model = AppModel.preview(options)
        model.scope = scope
        await model.overview.refresh(scope: scope)
        let controller = MenuBarController(model: model)
        // The app's own status item holds the real hot key in the test host.
        controller.isHotKeyRegistered = true
        return controller
    }

    private func snapshot(
        _ controller: MenuBarController, named name: String, selection: String? = nil, typeSize: DynamicTypeSize? = nil,
        schemes: [ColorScheme] = [.light, .dark]
    ) throws {
        let view = MenuBarPopover(controller: controller, selection: selection, keepsState: true)
            .lineupEnvironment(controller.model)
            .tint(Color.hub.tint)
            .dynamicTypeSize(typeSize ?? .large)
        for scheme in schemes {
            let data = try PopoverCapture.png(of: view, size: MenuBarPopover.size, colorScheme: scheme, settle: 1.5)
            attach(data, "menubar-\(name)-mac-\(scheme == .dark ? "dark" : "light")\(typeSize == nil ? "" : "-ax").png")
        }
    }

    private func attach(_ data: Data, _ name: String) {
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testPopoverStates() async throws {
        try snapshot(await controller(), named: "popover")
        let selected = await controller()
        try snapshot(selected, named: "popover-row-actions", selection: selected.attention.dropFirst(2).first?.id)
        try snapshot(await controller(scope: .perso), named: "popover-perso")
        try snapshot(await controller(MockOptions(scenario: .empty, clock: .fixed(.now))), named: "popover-clear")
        try snapshot(await controller(MockOptions(scenario: .failing, clock: .fixed(.now))), named: "popover-failing")
        try snapshot(await controller(MockOptions(scenario: .unpaired, clock: .fixed(.now))), named: "popover-unpaired", schemes: [.light])
        let never = await controller()
        never.model.pairing = .unpaired
        try snapshot(never, named: "popover-never-paired", schemes: [.light])
        try snapshot(await controller(), named: "popover", typeSize: .accessibility2, schemes: [.light])
    }

    func testPopoverLiveAndField() async throws {
        let live = await controller()
        live.timersOverride = Self.timers(now: .now)
        live.workoutOverride = try await Self.workout(live.model, now: .now)
        try snapshot(live, named: "popover-live")

        let quick = await controller()
        quick.query = "rappel demain 18 h 30 appeler le comptable"
        try snapshot(quick, named: "popover-quick-add")

        let search = await controller()
        search.query = "shop"
        try snapshot(search, named: "popover-search")

        let failing = await controller(MockOptions(scenario: .failing, clock: .fixed(.now)))
        failing.query = "rappel demain 9h appeler le comptable"
        try snapshot(failing, named: "popover-failing-quick-add", schemes: [.light])
    }

    func testIconTones() throws {
        let signals: [MenuBarSignal] = [
            MenuBarSignal(badge: .count(3), isRinging: false, countdown: nil),
            MenuBarSignal(badge: .count(12), isRinging: false, countdown: "4:12"),
            MenuBarSignal(badge: .pending, isRinging: false, countdown: nil),
            MenuBarSignal(badge: .ready, isRinging: false, countdown: nil),
            .quiet,
            MenuBarSignal(badge: .count(2), isRinging: true, countdown: nil),
        ]
        let strip = HStack(spacing: 28) {
            ForEach(Array(signals.enumerated()), id: \.offset) { _, signal in
                HStack(spacing: 3) {
                    Image(nsImage: MenuBarIcon.image(for: signal))
                    if let countdown = signal.countdown { Text(countdown).monospacedDigit() }
                }
            }
        }
        .font(.system(size: 13))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.bar)
        for scheme in [ColorScheme.light, .dark] {
            let data = try MacSnapshot.png(of: strip, size: CGSize(width: 420, height: 28), colorScheme: scheme, scale: 3)
            attach(data, "menubar-icon-mac-\(scheme == .dark ? "dark" : "light").png")
        }
    }

    // MARK: Logic

    /// The main window closed, as a menu bar app usually runs: "Ouvrir Lineup" opens it again.
    func testShowAppReopensClosedMainWindow() async throws {
        // The host app's own status item: its label hands over the scene's `openWindow`.
        try await settle(until: 5) { MenuBarController.running != nil }
        let menuBar = try XCTUnwrap(MenuBarController.running, "the status item's label never started its controller")
        let described = { NSApp.windows.map { "\(type(of: $0)) \($0.identifier?.rawValue ?? "-") \($0.isVisible)" } }
        XCTAssertTrue(NSApp.windows.contains { MenuBarController.isMainWindow($0) }, "no main window at launch: \(described())")

        for window in NSApp.windows where MenuBarController.isMainWindow(window) { window.close() }
        try await settle(until: 2) { !NSApp.windows.contains { MenuBarController.isMainWindow($0) && $0.isVisible } }
        XCTAssertFalse(NSApp.windows.contains { MenuBarController.isMainWindow($0) && $0.isVisible })

        menuBar.showApp()
        try await settle(until: 5) { NSApp.windows.contains { MenuBarController.isMainWindow($0) && $0.isVisible } }
        let visible = NSApp.windows.filter { MenuBarController.isMainWindow($0) && $0.isVisible }
        XCTAssertEqual(visible.count, 1, "windows: \(described())")

        menuBar.showApp()
        try await settle(until: 1) { false }
        XCTAssertEqual(NSApp.windows.filter { MenuBarController.isMainWindow($0) && $0.isVisible }.count, 1, "a second call brings the same window forward")
    }

    private func settle(until seconds: TimeInterval, _ done: () -> Bool) async throws {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end, !done() {
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    func testFieldAndClearedRows() async throws {
        let field = await controller()
        field.query = "shop"
        field.popoverDisappeared()
        XCTAssertEqual(field.query, "", "the hot key never opens on an old search")

        let unpaired = await controller(MockOptions(scenario: .unpaired, clock: .fixed(.now)))
        unpaired.query = "rappel demain 9h appeler"
        XCTAssertFalse(unpaired.submit(), "nothing is created while the device is not paired")
        XCTAssertEqual(unpaired.query, "rappel demain 9h appeler")
    }

    func testSignalFollowsTheDevBand() async throws {
        let standard = await controller(MockOptions.fixed)
        guard case .count(let count) = standard.signal.badge else { return XCTFail("expected a red count, got \(standard.signal.badge)") }
        XCTAssertEqual(count, standard.attention.filter { ($0.kind == .pr || $0.kind == .build) && $0.tone == .attention }.count)

        var overview = Overview()
        XCTAssertEqual(MenuBarSignal.badge(of: overview), .none)
        overview.ready = [AttentionItem(kind: .pr, itemID: "1", space: .pro, title: "x", reason: .merge, tone: .ok)]
        XCTAssertEqual(MenuBarSignal.badge(of: overview), .ready)
        overview.running = [AttentionItem(kind: .build, itemID: "2", space: .pro, title: "y", reason: .running, tone: .pending)]
        XCTAssertEqual(MenuBarSignal.badge(of: overview), .pending)
        overview.attention = [AttentionItem(kind: .pr, itemID: "3", space: .pro, title: "z", reason: .ciFix, tone: .attention)]
        XCTAssertEqual(MenuBarSignal.badge(of: overview), .count(1))

        let now = Date.now
        let signal = MenuBarSignal(overview: nil, timers: Self.timers(now: now), now: now)
        XCTAssertTrue(signal.isRinging)
        XCTAssertNil(signal.countdown)
        var running = TimerBoard()
        running.start(key: "free:a", label: "Pâtes", guide: "", seconds: 252, at: now)
        XCTAssertEqual(MenuBarSignal(overview: nil, timers: running, now: now).countdown, "4:12")
    }

    func testQuickReminder() {
        let thursday = LocalDay(year: 2026, month: 11, day: 26)
        let afternoon = LocalTime(hour: 15, minute: 30)
        func parse(_ text: String) -> QuickReminder.Parse { QuickReminder.parse(text, today: thursday, now: afternoon) }
        func reminder(_ title: String, _ day: LocalDay, _ hour: Int? = nil, _ minute: Int = 0) -> QuickReminder.Parse {
            .reminder(QuickReminder(title: title, day: day, time: hour.map { LocalTime(hour: $0, minute: minute) }))
        }
        let friday = thursday.adding(days: 1)

        XCTAssertEqual(parse("rappel demain 9h appeler le comptable"), reminder("Appeler le comptable", friday, 9))
        XCTAssertEqual(parse("Rappel appeler le comptable demain à 9h30"), reminder("Appeler le comptable", friday, 9, 30))
        XCTAssertEqual(parse("rappel 14h sortir le linge"), reminder("Sortir le linge", friday, 14))
        XCTAssertEqual(parse("rappel 18:45 sortir le linge"), reminder("Sortir le linge", thursday, 18, 45))
        XCTAssertEqual(parse("rappel demain 18 h appeler"), reminder("Appeler", friday, 18))
        XCTAssertEqual(parse("rappel demain 18 h 30 appeler"), reminder("Appeler", friday, 18, 30))
        XCTAssertEqual(parse("rappel appeler demain à 9 h 05"), reminder("Appeler", friday, 9, 5))
        XCTAssertEqual(parse("rappel lundi payer le loyer"), reminder("Payer le loyer", LocalDay(year: 2026, month: 11, day: 30)))
        XCTAssertEqual(parse("rappel jeudi payer le loyer"), reminder("Payer le loyer", LocalDay(year: 2026, month: 12, day: 3)))
        XCTAssertEqual(parse("rappel le 5 déc. 10h dentiste"), reminder("Dentiste", LocalDay(year: 2026, month: 12, day: 5), 10))
        XCTAssertEqual(parse("rappel 3/01 renouveler le passeport"), reminder("Renouveler le passeport", LocalDay(year: 2027, month: 1, day: 3)))
        XCTAssertEqual(parse("rappelle-moi après-demain d'arroser"), reminder("D'arroser", thursday.adding(days: 2)))
        XCTAssertEqual(parse("rappel demain 9h"), .missingTitle)
        XCTAssertEqual(parse("rappel demain 9 h"), .missingTitle)
        XCTAssertEqual(parse("widgets 412"), .notReminder)
        XCTAssertEqual(QuickReminder(title: "A", day: friday, time: LocalTime(hour: 9, minute: 0)).on, "2026-11-27 09:00")
    }

    func testHotKeyShortcut() {
        let defaults = UserDefaults(suiteName: "menubar-hotkey-\(UUID().uuidString)")!
        XCTAssertEqual(GlobalHotKey.Shortcut.saved(in: defaults), .standard)
        XCTAssertEqual(GlobalHotKey.Shortcut.standard.display, "⌃⌥Espace")
        let custom = GlobalHotKey.Shortcut(keyCode: GlobalHotKey.Shortcut.standard.keyCode, modifiers: 256 | 512)
        custom.save(in: defaults)
        XCTAssertEqual(GlobalHotKey.Shortcut.saved(in: defaults), custom)
        XCTAssertEqual(custom.display, "⇧⌘Espace")
    }

    // MARK: Fixtures

    /// Two timers counting and one ringing.
    static func timers(now: Date) -> TimerBoard {
        var board = TimerBoard()
        board.start(key: "free:pasta", label: "Cuisson des pâtes", guide: "", seconds: 252, at: now)
        board.start(key: "rice:3", label: "Repos du riz", guide: "Riz pilaf", seconds: 600, at: now)
        board.start(key: "free:eggs", label: "Œufs mollets", guide: "", seconds: 360, at: now.addingTimeInterval(-400))
        _ = board.tick(at: now)
        return board
    }

    /// The fixtures' workout, on its second step with 38 s left.
    static func workout(_ model: AppModel, now: Date) async throws -> WorkoutEngine.Live {
        let summaries = try await model.repository.client.send(Routes.Guides.list()).guides
        let id = try XCTUnwrap(summaries.first { $0.kind == .workout }?.id)
        let guide = try await model.repository.client.send(Routes.Guides.get(id)).guide
        let session = try XCTUnwrap(guide.sessions.first)
        let timeline = Timeline(session)
        return WorkoutEngine.Live(
            guide: guide, session: 0, timeline: timeline,
            run: RunState(session: 0, index: min(1, timeline.steps.count - 1), startedAt: now.addingTimeInterval(-300)),
            stepEndsAt: now.addingTimeInterval(38), pausedRemaining: nil
        )
    }
}

/// The popover as its own window draws it: borderless, 360 × 480. `MacSnapshot` hosts views in a
/// titled window that grows by its title bar, then scales the capture back to the requested
/// size, which squeezed the popover to about 450 pt and showed a title bar it does not have.
@MainActor
private enum PopoverCapture {
    private typealias WindowListImage = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?

    static func png(of view: some View, size: CGSize, colorScheme: ColorScheme, scale: CGFloat = 2, settle: TimeInterval) throws -> Data {
        // The C symbol needs no screen recording permission for the caller's own windows.
        let symbol = try XCTUnwrap(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"))
        let windowImage = unsafeBitCast(symbol, to: WindowListImage.self)

        let union = NSScreen.screens.reduce(CGRect.null) { $0.union($1.frame) }
        let origin = union.isNull ? CGPoint.zero : union.origin
        let frame = CGRect(x: origin.x - size.width - 4000, y: origin.y - size.height - 4000, width: size.width, height: size.height)
        let window = BorderlessWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
        window.backgroundColor = .windowBackgroundColor
        window.animationBehavior = .none
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height).environment(\.colorScheme, colorScheme))
        host.sizingOptions = []
        window.contentView = host
        window.setFrame(frame, display: false)
        window.makeKeyAndOrderFront(nil)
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

        let image = try XCTUnwrap(windowImage(.null, 1 << 3, UInt32(window.windowNumber), 1 << 0)?.takeRetainedValue())
        XCTAssertEqual(CGFloat(image.height) / CGFloat(image.width), size.height / size.width, accuracy: 0.01, "the capture is not the popover's shape")
        let pixels = CGSize(width: size.width * scale, height: size.height * scale)
        let output = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(pixels.width), pixelsHigh: Int(pixels.height), bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: output)
        NSGraphicsContext.current?.imageInterpolation = .high
        let rect = CGRect(origin: .zero, size: pixels)
        (window.appearance ?? NSAppearance.currentDrawing()).performAsCurrentDrawingAppearance {
            NSColor.windowBackgroundColor.setFill()
            rect.fill()
        }
        NSGraphicsContext.current?.cgContext.draw(image, in: rect)
        NSGraphicsContext.restoreGraphicsState()
        return try XCTUnwrap(output.representation(using: .png, properties: [:]))
    }

    private final class BorderlessWindow: NSWindow {
        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { true }

        override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
            frameRect
        }
    }
}
