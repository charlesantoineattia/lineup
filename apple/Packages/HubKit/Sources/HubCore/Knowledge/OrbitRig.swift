import Foundation

public typealias Vec3 = SIMD3<Double>
public typealias Vec2 = SIMD2<Double>

/// A size or a point on screen, in points.
public struct Viewport: Sendable, Hashable {
    public var width: Double
    public var height: Double

    public init(width: Double, height: Double) {
        self.width = max(width, 1)
        self.height = max(height, 1)
    }

    public var aspect: Double { width / height }
    public var center: Vec2 { Vec2(width / 2, height / 2) }
}

/// The turntable camera of Savoir (DESIGN §7.12.6): it orbits a pivot with a level horizon,
/// pitch clamped to ±85°, distance clamped between 0.08 and 4 map radii. All maths, no renderer.
public struct OrbitRig: Sendable, Hashable {
    public static let verticalFieldOfView = 50.0 * .pi / 180
    public static let maxPitch = 85.0 * .pi / 180
    public static let minDistance = 0.08
    public static let maxDistanceRadii = 4.0
    /// Radians of orbit per point dragged.
    public static let orbitSpeed = 0.008
    /// One keyboard orbit step (DESIGN §7.12.6: 15°).
    public static let keyStep = 15.0 * .pi / 180

    public var pivot: Vec3
    public var distance: Double
    public var yaw: Double
    public var pitch: Double
    /// The map's radius in map units, for the distance clamp and the label tiers.
    public var mapRadius: Double

    public init(pivot: Vec3 = .zero, distance: Double = 3, yaw: Double = 0.6, pitch: Double = 0.35, mapRadius: Double = 1) {
        self.pivot = pivot
        self.mapRadius = max(mapRadius, 0.1)
        self.distance = distance
        self.yaw = yaw
        self.pitch = pitch
        clamp()
    }

    /// Set by `fitting`: a tall phone screen needs more than 4 radii to show the whole map, and
    /// Vue d'ensemble must always fit.
    public var fitDistance: Double?

    public var maxDistance: Double { max(Self.maxDistanceRadii * mapRadius, (fitDistance ?? 0) * 1.1) }

    public mutating func clamp() {
        distance = min(max(distance, Self.minDistance), maxDistance)
        pitch = min(max(pitch, -Self.maxPitch), Self.maxPitch)
        yaw = Self.wrap(yaw)
    }

    // MARK: Camera frame

    public var eye: Vec3 {
        pivot + distance * Vec3(cos(pitch) * sin(yaw), sin(pitch), cos(pitch) * cos(yaw))
    }

    /// Unit vectors of the camera: forward (towards the pivot), right and up on screen.
    public var basis: (forward: Vec3, right: Vec3, up: Vec3) {
        let forward = Vec3.normalized(pivot - eye)
        let right = Vec3.normalized(Vec3.cross(forward, Vec3(0, 1, 0)))
        let up = Vec3.cross(right, forward)
        return (forward, right, up)
    }

    /// Points per map unit on the focus plane (the plane through the pivot facing the camera).
    public func pointsPerUnit(in viewport: Viewport) -> Double {
        focalLength(in: viewport) / distance
    }

    public func focalLength(in viewport: Viewport) -> Double {
        (viewport.height / 2) / tan(Self.verticalFieldOfView / 2)
    }

    /// Far, mid or near: how much of the map the camera sees (DESIGN §7.12.5).
    public var tier: LabelTier {
        LabelTier(distanceInRadii: distance / mapRadius)
    }

    // MARK: Gestures

    public mutating func orbit(by translation: Vec2) {
        yaw -= translation.x * Self.orbitSpeed
        pitch += translation.y * Self.orbitSpeed
        clamp()
    }

    public mutating func orbit(yaw deltaYaw: Double, pitch deltaPitch: Double) {
        yaw += deltaYaw
        pitch += deltaPitch
        clamp()
    }

    /// Moves the pivot so the focus plane follows the fingers.
    public mutating func pan(by translation: Vec2, in viewport: Viewport) {
        let (_, right, up) = basis
        let unitsPerPoint = 1 / pointsPerUnit(in: viewport)
        pivot -= right * (translation.x * unitsPerPoint)
        pivot += up * (translation.y * unitsPerPoint)
    }

    /// Zooms by `factor` (over 1 moves closer), keeping the focus-plane point under `anchor`
    /// where it is on screen: zoom toward the pinch centre or the pointer.
    public mutating func zoom(by factor: Double, toward anchor: Vec2? = nil, in viewport: Viewport) {
        guard factor > 0, factor.isFinite else { return }
        let target = min(max(distance / factor, Self.minDistance), maxDistance)
        let applied = distance / target
        if let anchor {
            let point = focusPlanePoint(under: anchor, in: viewport)
            pivot += (point - pivot) * (1 - 1 / applied)
        }
        distance = target
    }

    /// The point of the focus plane drawn at `screen`.
    public func focusPlanePoint(under screen: Vec2, in viewport: Viewport) -> Vec3 {
        let (_, right, up) = basis
        let unitsPerPoint = 1 / pointsPerUnit(in: viewport)
        let offset = screen - viewport.center
        return pivot + right * (offset.x * unitsPerPoint) - up * (offset.y * unitsPerPoint)
    }

    // MARK: Framing

    /// The pose that frames every point (Vue d'ensemble), keeping the current angles. It fits
    /// what the camera sees from those angles, width and height apart, so a flat cloud on a tall
    /// screen fills the width instead of a sphere around it.
    public func fitting(_ points: [Vec3], in viewport: Viewport, margin: Double = 1.08) -> OrbitRig {
        guard !points.isEmpty else { return self }
        let (forward, right, up) = basis
        let centre = BoundingSphere(points).center
        var low = Vec2(Double.infinity, Double.infinity)
        var high = -low
        for p in points {
            let d = p - centre
            let s = Vec2(Vec3.dot(d, right), Vec3.dot(d, up))
            low = Vec2(Swift.min(low.x, s.x), Swift.min(low.y, s.y))
            high = Vec2(Swift.max(high.x, s.x), Swift.max(high.y, s.y))
        }
        let middle = (low + high) / 2
        var rig = self
        rig.pivot = centre + right * middle.x + up * middle.y
        let tanVertical = tan(Self.verticalFieldOfView / 2) / margin
        let tanHorizontal = tanVertical * viewport.aspect
        // A point at depth `distance + z` stays on screen while |x| <= (distance + z) * tan.
        var distance = 0.05 / tanVertical
        for p in points {
            let d = p - rig.pivot
            let needed = Swift.max(abs(Vec3.dot(d, right)) / tanHorizontal, abs(Vec3.dot(d, up)) / tanVertical) - Vec3.dot(d, forward)
            distance = Swift.max(distance, needed)
        }
        rig.distance = distance
        if points.count > 1 { rig.fitDistance = max(rig.fitDistance ?? 0, rig.distance) }
        rig.clamp()
        return rig
    }

    /// The pose that puts `point` at the pivot, in the near tier (fly-to).
    public func flying(to point: Vec3) -> OrbitRig {
        var rig = self
        rig.pivot = point
        rig.distance = min(distance, LabelTier.flyToDistance * mapRadius)
        rig.clamp()
        return rig
    }

    /// The pose between `self` (t = 0) and `other` (t = 1), with ease-in-out: pivot and
    /// distance move together (distance in log space, so the zoom feels even), angles take the
    /// short way round.
    public func interpolated(to other: OrbitRig, progress t: Double) -> OrbitRig {
        let e = Self.easeInOut(min(max(t, 0), 1))
        var rig = self
        rig.pivot = pivot + (other.pivot - pivot) * e
        rig.distance = exp(log(distance) + (log(other.distance) - log(distance)) * e)
        rig.yaw = yaw + Self.wrap(other.yaw - yaw) * e
        rig.pitch = pitch + (other.pitch - pitch) * e
        rig.mapRadius = other.mapRadius
        rig.fitDistance = max(fitDistance ?? 0, other.fitDistance ?? 0)
        rig.clamp()
        return rig
    }

    public static func easeInOut(_ t: Double) -> Double {
        t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
    }

    static func wrap(_ angle: Double) -> Double {
        var a = angle.truncatingRemainder(dividingBy: 2 * .pi)
        if a > .pi { a -= 2 * .pi }
        if a < -.pi { a += 2 * .pi }
        return a
    }
}

/// The three label tiers of DESIGN §7.12.5, from `distance / map radius`.
public enum LabelTier: String, Sendable, Hashable, CaseIterable {
    case far, mid, near

    public static let farThreshold = 2.2
    public static let nearThreshold = 0.7
    /// Where a fly-to lands: well inside the near tier.
    public static let flyToDistance = 0.62

    public init(distanceInRadii: Double) {
        if distanceInRadii > Self.farThreshold {
            self = .far
        } else if distanceInRadii >= Self.nearThreshold {
            self = .mid
        } else {
            self = .near
        }
    }
}

/// A sphere holding every point: the centre of the bounding box and the farthest point from it.
public struct BoundingSphere: Sendable, Hashable {
    public var center: Vec3
    public var radius: Double

    public init(_ points: [Vec3]) {
        guard let first = points.first else {
            center = .zero
            radius = 0
            return
        }
        var low = first
        var high = first
        for p in points {
            low = Vec3(Swift.min(low.x, p.x), Swift.min(low.y, p.y), Swift.min(low.z, p.z))
            high = Vec3(Swift.max(high.x, p.x), Swift.max(high.y, p.y), Swift.max(high.z, p.z))
        }
        let c = (low + high) / 2
        center = c
        radius = points.map { ($0 - c).length }.max() ?? 0
    }
}

extension SIMD3 where Scalar == Double {
    public var length: Double { (x * x + y * y + z * z).squareRoot() }

    public static func dot(_ a: Vec3, _ b: Vec3) -> Double { a.x * b.x + a.y * b.y + a.z * b.z }

    public static func cross(_ a: Vec3, _ b: Vec3) -> Vec3 {
        Vec3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
    }

    public static func normalized(_ v: Vec3) -> Vec3 {
        let l = v.length
        return l > 0 ? v / l : Vec3(0, 0, -1)
    }

    public init(_ point: KBPoint) {
        self.init(point.x, point.y, point.z)
    }
}

extension SIMD2 where Scalar == Double {
    public var length: Double { (x * x + y * y).squareRoot() }
}
