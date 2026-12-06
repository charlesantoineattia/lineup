import SwiftUI

/// The line of the app icon (`apple/Branding/Lineup.icon/Assets/line.svg`): flat water, the back
/// of the wave, the curl closing on its apex. Drawn in the icon's 1024 pt box.
public struct LineupLine: Shape {
    /// Where the flat water starts, in the 1024 box; the icon itself starts off-canvas at -160.
    var start: CGFloat

    public init(start: CGFloat = 40) {
        self.start = start
    }

    public func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 1024
        let origin = CGPoint(x: rect.midX - 512 * scale, y: rect.midY - 512 * scale)
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: origin.x + x * scale, y: origin.y + y * scale) }
        var path = Path()
        path.move(to: p(start, 740))
        path.addLine(to: p(196, 740))
        path.addCurve(to: p(598, 272), control1: p(421.12, 740), control2: p(348.76, 272))
        path.addCurve(to: p(812, 486), control1: p(716.19, 272), control2: p(812, 367.81))
        path.addCurve(to: p(799.09, 559.19), control1: p(812, 510.96), control2: p(807.63, 535.73))
        path.addCurve(to: p(588.89, 657.21), control1: p(768.12, 644.30), control2: p(674.01, 688.19))
        path.addCurve(to: p(553.28, 639.06), control1: p(576.33, 652.64), control2: p(564.36, 646.54))
        return path
    }

    /// The apex dot, in the same box.
    public static let apex = CGPoint(x: 644.98, y: 503.10)
    public static let apexRadius: CGFloat = 60
    public static let lineWidth: CGFloat = 112
}

/// The Lineup mark: the line and its orange apex, either bare (in the tint) or on the icon's
/// indigo tile. Decorative; it never replaces a word.
public struct LineupMark: View {
    public enum Style: Sendable {
        /// The line in the tint, the apex in orange: headers, onboarding.
        case glyph
        /// The full tile, as on the Home Screen.
        case tile
    }

    let style: Style
    @Environment(\.colorScheme) private var colorScheme

    public init(style: Style = .glyph) {
        self.style = style
    }

    public var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let scale = side / 1024
            ZStack {
                if style == .tile {
                    RoundedRectangle(cornerRadius: side * 0.225, style: .continuous)
                        .fill(LinearGradient(gradient: Color.hub.brandTile, startPoint: .top, endPoint: .bottom))
                }
                LineupLine(start: style == .tile ? -160 : 40)
                    .stroke(lineStyle, style: StrokeStyle(lineWidth: LineupLine.lineWidth * scale, lineCap: .round, lineJoin: .round))
                    .shadow(color: lineShadow, radius: 18 * scale, y: colorScheme == .dark ? 0 : 10 * scale)
                Circle()
                    .fill(LinearGradient(gradient: Color.hub.brandApexGradient, startPoint: .top, endPoint: .bottom))
                    .frame(width: LineupLine.apexRadius * 2 * scale, height: LineupLine.apexRadius * 2 * scale)
                    .shadow(color: Color.hub.brandApex.opacity(0.45), radius: 16 * scale)
                    .position(x: (LineupLine.apex.x - 512) * scale + proxy.size.width / 2, y: (LineupLine.apex.y - 512) * scale + proxy.size.height / 2)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipShape(.rect(cornerRadius: style == .tile ? side * 0.225 : 0, style: .continuous))
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private var lineStyle: AnyShapeStyle {
        switch style {
        case .glyph: AnyShapeStyle(Color.hub.tint)
        case .tile: AnyShapeStyle(LinearGradient(gradient: Color.hub.brandLineGradient, startPoint: .top, endPoint: .bottom))
        }
    }

    /// The light icon drops a soft shadow under its white line; the dark one glows lavender.
    private var lineShadow: Color {
        guard style == .tile else { return .clear }
        return colorScheme == .dark ? Color.hub.brandLine.opacity(0.35) : .black.opacity(0.18)
    }
}
