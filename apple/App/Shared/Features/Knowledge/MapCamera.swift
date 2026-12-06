import Foundation
import HubCore
import Observation

/// The camera of the map: the pose, the moves in flight (fly-to, Vue d'ensemble, inertia,
/// the first settle) and the Reduce Motion cross-fade. Poses are pure functions of time, so the
/// map draws only while something moves (render on demand, DESIGN §7.12.4).
@Observable @MainActor
final class MapCamera {
    struct Move {
        var from: OrbitRig
        var to: OrbitRig
        var start: Date
        var duration: TimeInterval
    }

    struct Inertia {
        enum Kind { case orbit, pan }
        var kind: Kind
        var base: OrbitRig
        /// Points per second at release.
        var velocity: Vec2
        var start: Date
    }

    struct Fade {
        var from: OrbitRig
        var start: Date
        static let duration: TimeInterval = 0.15
    }

    static let flyDuration: TimeInterval = 0.45
    static let settleDuration: TimeInterval = 0.5
    static let inertiaTimeConstant: TimeInterval = 0.32
    /// Once per launch (DESIGN §7.12.6).
    private static var hasSettledThisLaunch = false

    private(set) var rig: OrbitRig
    private(set) var move: Move?
    private(set) var inertia: Inertia?
    private(set) var fade: Fade?
    /// Bumped when a fly-to lands: the light haptic.
    private(set) var landings = 0
    var viewport = Viewport(width: 390, height: 700)
    /// Whether the camera has been placed on the graph yet.
    private(set) var isPlaced = false
    private var generation = 0

    init(rig: OrbitRig = OrbitRig()) {
        self.rig = rig
    }

    /// A second camera already on the graph at `pose`: the full-screen map gets its own, so the
    /// two maps never write each other's viewport.
    init(placedAt pose: OrbitRig) {
        rig = pose
        isPlaced = true
    }

    /// Jumps to `pose`, dropping whatever was moving: the pose handed back by the full-screen map.
    func take(_ pose: OrbitRig) {
        interrupt()
        fade = nil
        generation += 1
        rig = pose
        isPlaced = true
    }

    var isMoving: Bool { move != nil || inertia != nil || fade != nil }

    /// The pose to draw at `date`.
    func pose(at date: Date) -> OrbitRig {
        if let move {
            let t = (date.timeIntervalSince(move.start)) / move.duration
            return move.from.interpolated(to: move.to, progress: t)
        }
        if let inertia {
            return Self.coast(inertia, at: date, viewport: viewport)
        }
        return rig
    }

    /// Opacity of the old pose drawn over the new one during the Reduce Motion cross-fade.
    func fadeOpacity(at date: Date) -> Double {
        guard let fade else { return 0 }
        return max(0, 1 - date.timeIntervalSince(fade.start) / Fade.duration)
    }

    // MARK: Direct manipulation

    /// A finger or the pointer takes the camera: whatever moved stops where it is.
    func interrupt() {
        let now = Date()
        if move != nil || inertia != nil {
            rig = pose(at: now)
            move = nil
            inertia = nil
            generation += 1
        }
    }

    func orbit(by translation: Vec2) {
        interrupt()
        rig.orbit(by: translation)
    }

    func orbit(yaw: Double, pitch: Double) {
        interrupt()
        rig.orbit(yaw: yaw, pitch: pitch)
    }

    func pan(by translation: Vec2) {
        interrupt()
        rig.pan(by: translation, in: viewport)
    }

    func zoom(by factor: Double, toward anchor: Vec2?) {
        interrupt()
        rig.zoom(by: factor, toward: anchor, in: viewport)
    }

    /// Light inertia after a drag (off with Reduce Motion and Low Power Mode).
    func release(_ kind: Inertia.Kind, velocity: Vec2, enabled: Bool) {
        guard enabled, velocity.length > 80 else { return }
        let start = Date()
        inertia = Inertia(kind: kind, base: rig, velocity: velocity, start: start)
        let token = bump()
        let duration = Self.inertiaTimeConstant * 4
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard let self, self.generation == token, let inertia = self.inertia else { return }
            self.rig = Self.coast(inertia, at: start.addingTimeInterval(duration * 10), viewport: self.viewport)
            self.inertia = nil
        }
    }

    // MARK: Moves

    /// Moves to `target` in 450 ms, ease-in-out; a 150 ms cross-fade under Reduce Motion.
    func animate(to target: OrbitRig, reduceMotion: Bool, duration: TimeInterval = MapCamera.flyDuration, lands: Bool = false) {
        interrupt()
        let token = bump()
        if reduceMotion {
            fade = Fade(from: rig, start: Date())
            rig = target
            if lands { landings += 1 }
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(Fade.duration))
                guard let self, self.generation == token else { return }
                self.fade = nil
            }
            return
        }
        move = Move(from: rig, to: target, start: Date(), duration: duration)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard let self, self.generation == token else { return }
            self.rig = target
            self.move = nil
            if lands { self.landings += 1 }
        }
    }

    /// Places the camera on a new graph: the whole map, settling from 1.15× of the fit distance
    /// on the first appearance of the launch.
    func place(on points: [Vec3], mapRadius: Double, reduceMotion: Bool) {
        var base = rig
        base.mapRadius = mapRadius
        let fit = base.fitting(points, in: viewport)
        isPlaced = true
        guard !Self.hasSettledThisLaunch, !reduceMotion else {
            Self.hasSettledThisLaunch = true
            rig = fit
            return
        }
        Self.hasSettledThisLaunch = true
        var start = fit
        start.distance = fit.distance * 1.15
        rig = start
        animate(to: fit, reduceMotion: false, duration: Self.settleDuration)
    }

    /// Keeps the pose when the graph's radius changes (a refreshed graph).
    func updateMapRadius(_ radius: Double) {
        rig.mapRadius = radius
        rig.clamp()
    }

    func fitting(_ points: [Vec3]) -> OrbitRig {
        rig.fitting(points, in: viewport)
    }

    private func bump() -> Int {
        generation += 1
        return generation
    }

    private static func coast(_ inertia: Inertia, at date: Date, viewport: Viewport) -> OrbitRig {
        let elapsed = max(0, date.timeIntervalSince(inertia.start))
        let travelled = inertia.velocity * (inertiaTimeConstant * (1 - exp(-elapsed / inertiaTimeConstant)))
        var rig = inertia.base
        switch inertia.kind {
        case .orbit: rig.orbit(by: travelled)
        case .pan: rig.pan(by: travelled, in: viewport)
        }
        return rig
    }
}
