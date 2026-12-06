import SwiftUI

/// The motion vocabulary of DESIGN §13.1. Navigation, sheets and covers stay the system's own.
public enum HubMotion {
    /// The exercise block swap, the effort bar, the toast: spring, response 0.35, damping 0.8.
    public static let spring = Animation.spring(response: 0.35, dampingFraction: 0.8)
    /// Wash and gradient cross-fade between runner steps.
    public static let crossFade = Animation.easeInOut(duration: 0.4)
    /// A cleared row slides out.
    public static let rowClear = Animation.easeOut(duration: 0.2)
    /// A gauge fills from zero on first appearance.
    public static let gaugeFill = Animation.easeOut(duration: 0.6)
    /// One half of the 3, 2, 1 beat (1.0 → 1.06 → 1.0 in 180 ms).
    public static let beat = Animation.easeInOut(duration: 0.09)
    /// The Bilan pulse (1.0 → 1.04 → 1.0 in 500 ms).
    public static let pulse = Animation.easeInOut(duration: 0.25)
    /// The reps ring breathing at 0.25 Hz.
    public static let breathe = Animation.easeInOut(duration: 2).repeatForever(autoreverses: true)
    /// The skeleton shimmer: slow, so a loading list stays calm.
    public static let shimmer = Animation.linear(duration: 1.6).repeatForever(autoreverses: false)
    /// What replaces slides, zooms and springs under Reduce Motion.
    public static let reducedFade = Animation.easeInOut(duration: 0.2)

    /// The animation to use, given the Reduce Motion setting.
    public static func adapted(_ animation: Animation, reduceMotion: Bool) -> Animation {
        reduceMotion ? reducedFade : animation
    }

    /// A slide-and-fade by 16 pt, or a plain fade under Reduce Motion.
    public static func slide(edge: Edge, reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .move(edge: edge).combined(with: .opacity)
    }
}
