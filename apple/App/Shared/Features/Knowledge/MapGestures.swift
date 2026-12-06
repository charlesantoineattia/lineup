import HubCore
import HubDesign
import SwiftUI

#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// The camera gestures of DESIGN §7.12.6. iPhone: one finger orbits (not from the leading
/// 24 pt, so the back swipe still works), two fingers pan, a pinch zooms toward its centre, a
/// long press opens the node's menu. Mac: drag orbits, ⌥-drag pans, pinch zooms toward the
/// pointer (scrolling is in `PointerSupport`).
struct MapGestures: ViewModifier {
    let camera: MapCamera
    let inertia: Bool
    let longPress: (CGPoint) -> Void

    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .gesture(PanRecognizer(touches: 1, guardsLeadingEdge: true) { delta in
                camera.orbit(by: delta)
            } ended: { velocity in
                camera.release(.orbit, velocity: velocity, enabled: inertia)
            })
            .gesture(PanRecognizer(touches: 2, guardsLeadingEdge: false) { delta in
                camera.pan(by: delta)
            } ended: { velocity in
                camera.release(.pan, velocity: velocity, enabled: inertia)
            })
            .gesture(PinchRecognizer { factor, location in
                camera.zoom(by: factor, toward: location)
            })
            .gesture(LongPressRecognizer(began: longPress))
        #else
        content
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { value in
                        let delta = Vec2(value.translation.width - last.width, value.translation.height - last.height)
                        last = value.translation
                        if NSEvent.modifierFlags.contains(.option) { camera.pan(by: delta) } else { camera.orbit(by: delta) }
                    }
                    .onEnded { value in
                        last = .zero
                        let velocity = Vec2(value.velocity.width, value.velocity.height)
                        camera.release(NSEvent.modifierFlags.contains(.option) ? .pan : .orbit, velocity: velocity, enabled: inertia)
                    }
            )
            .simultaneousGesture(
                MagnifyGesture()
                    .onChanged { value in
                        let factor = value.magnification / lastMagnification
                        lastMagnification = value.magnification
                        camera.zoom(by: factor, toward: Vec2(value.startLocation.x, value.startLocation.y))
                    }
                    .onEnded { _ in lastMagnification = 1 }
            )
        #endif
    }

    @State private var last: CGSize = .zero
    @State private var lastMagnification: CGFloat = 1
}

#if os(iOS)
struct PanRecognizer: UIGestureRecognizerRepresentable {
    let touches: Int
    let guardsLeadingEdge: Bool
    let changed: (Vec2) -> Void
    let ended: (Vec2) -> Void

    init(touches: Int, guardsLeadingEdge: Bool, changed: @escaping (Vec2) -> Void, ended: @escaping (Vec2) -> Void) {
        self.touches = touches
        self.guardsLeadingEdge = guardsLeadingEdge
        self.changed = changed
        self.ended = ended
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> GestureCoordinator {
        GestureCoordinator(guardsLeadingEdge: guardsLeadingEdge)
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.minimumNumberOfTouches = touches
        recognizer.maximumNumberOfTouches = touches
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let translation = recognizer.translation(in: recognizer.view)
        switch recognizer.state {
        case .began:
            context.coordinator.last = translation
        case .changed:
            let delta = Vec2(translation.x - context.coordinator.last.x, translation.y - context.coordinator.last.y)
            context.coordinator.last = translation
            changed(delta)
        case .ended:
            let velocity = recognizer.velocity(in: recognizer.view)
            ended(Vec2(velocity.x, velocity.y))
        default:
            break
        }
    }
}

struct PinchRecognizer: UIGestureRecognizerRepresentable {
    let changed: (Double, Vec2) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> GestureCoordinator {
        GestureCoordinator(guardsLeadingEdge: false)
    }

    func makeUIGestureRecognizer(context: Context) -> UIPinchGestureRecognizer {
        let recognizer = UIPinchGestureRecognizer()
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPinchGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began:
            context.coordinator.lastScale = recognizer.scale
        case .changed:
            let factor = recognizer.scale / max(context.coordinator.lastScale, 0.001)
            context.coordinator.lastScale = recognizer.scale
            let location = context.converter.localLocation
            changed(Double(factor), Vec2(location.x, location.y))
        default:
            break
        }
    }
}

struct LongPressRecognizer: UIGestureRecognizerRepresentable {
    let began: (CGPoint) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> GestureCoordinator {
        GestureCoordinator(guardsLeadingEdge: false)
    }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = 0.45
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        if recognizer.state == .began { began(context.converter.localLocation) }
    }
}

final class GestureCoordinator: NSObject, UIGestureRecognizerDelegate {
    let guardsLeadingEdge: Bool
    var last: CGPoint = .zero
    var lastScale: CGFloat = 1

    init(guardsLeadingEdge: Bool) {
        self.guardsLeadingEdge = guardsLeadingEdge
    }

    func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard guardsLeadingEdge else { return true }
        let inWindow = recognizer.location(in: nil)
        let isRTL = recognizer.view?.effectiveUserInterfaceLayoutDirection == .rightToLeft
        let width = recognizer.view?.window?.bounds.width ?? .infinity
        let fromLeading = isRTL ? width - inWindow.x : inWindow.x
        return fromLeading > MapMetrics.edgeSwipeGuard
    }

    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }
}
#endif

/// The pointer on the Mac: hover lights a node, scrolling pans, ⌘-scroll and a mouse wheel
/// zoom toward the pointer. A no-op on iPhone.
struct PointerSupport: ViewModifier {
    let camera: MapCamera
    let hover: (CGPoint?) -> Void

    #if os(macOS)
    @State private var location: CGPoint?
    @State private var monitor: Any?
    #endif

    func body(content: Content) -> some View {
        #if os(macOS)
        content
            .onContinuousHover { phase in
                switch phase {
                case .active(let point):
                    location = point
                    hover(point)
                case .ended:
                    location = nil
                    hover(nil)
                }
            }
            .onAppear { install() }
            .onDisappear { remove() }
        #else
        content
        #endif
    }

    #if os(macOS)
    private func install() {
        guard monitor == nil else { return }
        let camera = camera
        let location = $location
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            guard let point = location.wrappedValue else { return event }
            MainActor.assumeIsolated {
                let anchor = Vec2(point.x, point.y)
                if event.modifierFlags.contains(.command) || !event.hasPreciseScrollingDeltas {
                    let factor = exp(Double(event.scrollingDeltaY) * (event.hasPreciseScrollingDeltas ? 0.01 : 0.08))
                    camera.zoom(by: factor, toward: anchor)
                } else {
                    camera.pan(by: Vec2(Double(event.scrollingDeltaX), Double(event.scrollingDeltaY)))
                }
            }
            return nil
        }
    }

    private func remove() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
    #endif
}
