import SwiftUI

#if os(iOS)
import UIKit
public typealias PlatformColor = UIColor
public typealias PlatformImage = UIImage
#elseif os(macOS)
import AppKit
public typealias PlatformColor = NSColor
public typealias PlatformImage = NSImage
#endif

extension Color {
    /// A colour computed in code that still follows the appearance and Increase Contrast.
    static func dynamic(
        light: PlatformColor,
        dark: PlatformColor,
        highContrastLight: PlatformColor,
        highContrastDark: PlatformColor
    ) -> Color {
        #if os(iOS)
        Color(uiColor: UIColor { traits in
            let isDark = traits.userInterfaceStyle == .dark
            let isHigh = traits.accessibilityContrast == .high
            switch (isDark, isHigh) {
            case (false, false): return light
            case (true, false): return dark
            case (false, true): return highContrastLight
            case (true, true): return highContrastDark
            }
        })
        #else
        Color(nsColor: NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [
                .aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua,
            ])
            switch match {
            case .darkAqua: return dark
            case .accessibilityHighContrastAqua: return highContrastLight
            case .accessibilityHighContrastDarkAqua: return highContrastDark
            default: return light
            }
        })
        #endif
    }
}

extension Color {
    /// `secondaryLabel`, or `label` when Increase Contrast is on.
    static var secondaryUnlessHighContrast: Color {
        #if os(iOS)
        Color(uiColor: UIColor { traits in
            (traits.accessibilityContrast == .high ? UIColor.label : UIColor.secondaryLabel).resolvedColor(with: traits)
        })
        #else
        Color(nsColor: NSColor(name: nil) { appearance in
            let high = appearance.bestMatch(from: [.accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]) != nil
            return high ? .labelColor : .secondaryLabelColor
        })
        #endif
    }
}

extension Image {
    init(platformImage: PlatformImage) {
        #if os(iOS)
        self.init(uiImage: platformImage)
        #else
        self.init(nsImage: platformImage)
        #endif
    }
}
