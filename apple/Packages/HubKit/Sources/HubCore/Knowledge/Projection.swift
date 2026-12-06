import Foundation

/// A world point seen by the camera: where it lands on screen and how far it is.
public struct Projected: Sendable, Hashable {
    public var point: Vec2
    /// Distance along the view direction; 0 or less is behind the camera.
    public var depth: Double
    /// Points per map unit at that depth.
    public var scale: Double

    public var isInFront: Bool { depth > Projection.nearPlane }
}

/// The perspective projection of an `OrbitRig` into a viewport (y down, origin top-left).
public struct Projection: Sendable {
    public static let nearPlane = 0.01

    public let rig: OrbitRig
    public let viewport: Viewport
    let eye: Vec3
    let forward: Vec3
    let right: Vec3
    let up: Vec3
    let focal: Double

    public init(rig: OrbitRig, viewport: Viewport) {
        self.rig = rig
        self.viewport = viewport
        eye = rig.eye
        (forward, right, up) = rig.basis
        focal = rig.focalLength(in: viewport)
    }

    public func project(_ world: Vec3) -> Projected {
        let d = world - eye
        let depth = Vec3.dot(d, forward)
        guard depth > Self.nearPlane else {
            return Projected(point: Vec2(-1e6, -1e6), depth: depth, scale: 0)
        }
        let scale = focal / depth
        let x = viewport.width / 2 + Vec3.dot(d, right) * scale
        let y = viewport.height / 2 - Vec3.dot(d, up) * scale
        return Projected(point: Vec2(x, y), depth: depth, scale: scale)
    }

    /// Whether a projected point (with its radius in points) touches the viewport.
    public func isVisible(_ projected: Projected, radius: Double = 0, margin: Double = 0) -> Bool {
        guard projected.isInFront else { return false }
        let p = projected.point
        let pad = radius + margin
        return p.x >= -pad && p.y >= -pad && p.x <= viewport.width + pad && p.y <= viewport.height + pad
    }

    /// The depth of the focus plane: the pivot's.
    public var focusDepth: Double { rig.distance }
}
