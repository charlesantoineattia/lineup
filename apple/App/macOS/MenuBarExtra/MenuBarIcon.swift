import AppKit
import HubDesign

/// Draws the status item's picture. A template image would lose the badge's colour, so the
/// glyph is drawn in the label colour of the menu bar's own appearance, resolved at draw time.
enum MenuBarIcon {
    static let height: CGFloat = 18

    static func image(for signal: MenuBarSignal) -> NSImage {
        let width: CGFloat = switch (signal.isRinging, signal.badge) {
        case (true, _): 18
        case (false, .count(let count)): count > 9 ? 27 : 24
        case (false, .pending), (false, .ready): 21
        case (false, .none): 18
        }
        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { rect in
            draw(signal, in: rect)
            return true
        }
        image.isTemplate = false
        image.accessibilityDescription = signal.accessibilityLabel
        return image
    }

    private static func draw(_ signal: MenuBarSignal, in rect: NSRect) {
        if signal.isRinging {
            symbol("bell.fill", color: token("timerAlarm"), pointSize: 14, weight: .semibold)
                .map { centered($0, at: NSPoint(x: rect.midX, y: rect.midY)) }
            return
        }
        guard let glyph = symbol("tray.full", color: .labelColor, pointSize: 14, weight: .regular) else { return }
        centered(glyph, at: NSPoint(x: 9, y: rect.midY))

        switch signal.badge {
        case .none:
            break
        case .count(let count):
            countBadge(count, in: rect)
        case .pending:
            dot(color: token("statusPending"), in: rect)
        case .ready:
            dot(color: token("statusOk"), in: rect)
        }
    }

    private static func countBadge(_ count: Int, in rect: NSRect) {
        let text = count > 99 ? "99+" : "\(count)"
        let font = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .bold)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
        let size = (text as NSString).size(withAttributes: attributes)
        let badgeHeight: CGFloat = 11
        let badgeWidth = max(badgeHeight, ceil(size.width) + 5)
        let badge = NSRect(x: rect.maxX - badgeWidth, y: rect.maxY - badgeHeight - 0.5, width: badgeWidth, height: badgeHeight)
        knockout(badge.insetBy(dx: -1.5, dy: -1.5))
        token("statusAttention").setFill()
        NSBezierPath(roundedRect: badge, xRadius: badgeHeight / 2, yRadius: badgeHeight / 2).fill()
        let origin = NSPoint(x: badge.midX - size.width / 2, y: badge.midY - size.height / 2 + 0.5)
        (text as NSString).draw(at: origin, withAttributes: attributes)
    }

    private static func dot(color: NSColor, in rect: NSRect) {
        let diameter: CGFloat = 7
        let dot = NSRect(x: rect.maxX - diameter - 0.5, y: rect.maxY - diameter - 1.5, width: diameter, height: diameter)
        knockout(dot.insetBy(dx: -1.5, dy: -1.5))
        color.setFill()
        NSBezierPath(ovalIn: dot).fill()
    }

    /// Clears a ring around the badge, so it reads on the glyph without an outline colour.
    private static func knockout(_ rect: NSRect) {
        guard let context = NSGraphicsContext.current else { return }
        context.saveGraphicsState()
        context.compositingOperation = .clear
        NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2).fill()
        context.restoreGraphicsState()
    }

    private static func symbol(_ name: String, color: NSColor, pointSize: CGFloat, weight: NSFont.Weight) -> NSImage? {
        let configuration = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
            .applying(NSImage.SymbolConfiguration(paletteColors: [resolved(color)]))
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(configuration)
    }

    private static func centered(_ image: NSImage, at center: NSPoint) {
        let size = image.size
        image.draw(in: NSRect(x: (center.x - size.width / 2).rounded(), y: (center.y - size.height / 2).rounded(), width: size.width, height: size.height))
    }

    /// A dynamic colour pinned to the appearance being drawn (the menu bar's, light or dark).
    private static func resolved(_ color: NSColor) -> NSColor {
        var result = color
        NSAppearance.currentDrawing().performAsCurrentDrawingAppearance {
            result = color.usingColorSpace(.sRGB) ?? color
        }
        return result
    }

    private static func token(_ name: String) -> NSColor {
        resolved(NSColor(named: name, bundle: .hubDesign) ?? .systemGray)
    }
}
