/**
 * The turntable camera of Savoir (DESIGN §7.12.6), the native `OrbitRig` in TypeScript: it
 * orbits a pivot with a level horizon, pitch clamped to ±85°, distance between 0.08 and
 * 4 map radii. Pure maths; the renderer and the gestures use it.
 */

import type { Vec3 } from './model';

export const FOV = (50 * Math.PI) / 180;
export const MAX_PITCH = (85 * Math.PI) / 180;
export const MIN_DISTANCE = 0.08;
export const MAX_DISTANCE_RADII = 4;
/** Radians of orbit per pixel dragged. */
export const ORBIT_SPEED = 0.008;
/** One keyboard orbit step: 15°. */
export const KEY_STEP = (15 * Math.PI) / 180;
export const FAR_TIER = 2.2;
export const NEAR_TIER = 0.7;
/** Where a fly-to lands: well inside the near tier. */
export const FLY_TO_RADII = 0.62;

export interface Viewport {
  width: number;
  height: number;
}

export interface Pose {
  pivot: Vec3;
  distance: number;
  yaw: number;
  pitch: number;
  mapRadius: number;
  /** Vue d'ensemble must always fit, even past 4 radii on a narrow window. */
  fitDistance: number;
}

export type LabelTier = 'far' | 'mid' | 'near';

export interface Basis {
  eye: Vec3;
  forward: Vec3;
  right: Vec3;
  up: Vec3;
}

const add = (a: Vec3, b: Vec3): Vec3 => ({ x: a.x + b.x, y: a.y + b.y, z: a.z + b.z });
const sub = (a: Vec3, b: Vec3): Vec3 => ({ x: a.x - b.x, y: a.y - b.y, z: a.z - b.z });
const scale = (a: Vec3, s: number): Vec3 => ({ x: a.x * s, y: a.y * s, z: a.z * s });
export const dot = (a: Vec3, b: Vec3): number => a.x * b.x + a.y * b.y + a.z * b.z;
const cross = (a: Vec3, b: Vec3): Vec3 => ({ x: a.y * b.z - a.z * b.y, y: a.z * b.x - a.x * b.z, z: a.x * b.y - a.y * b.x });
const length = (a: Vec3): number => Math.hypot(a.x, a.y, a.z);
const normalized = (a: Vec3): Vec3 => {
  const l = length(a);
  return l > 0 ? scale(a, 1 / l) : { x: 0, y: 0, z: -1 };
};

export function wrapAngle(angle: number): number {
  let a = angle % (2 * Math.PI);
  if (a > Math.PI) a -= 2 * Math.PI;
  if (a < -Math.PI) a += 2 * Math.PI;
  return a;
}

export function makePose(mapRadius = 1): Pose {
  return clampPose({ pivot: { x: 0, y: 0, z: 0 }, distance: 3, yaw: 0.6, pitch: 0.35, mapRadius: Math.max(mapRadius, 0.1), fitDistance: 0 });
}

export function maxDistance(pose: Pose): number {
  return Math.max(MAX_DISTANCE_RADII * pose.mapRadius, pose.fitDistance * 1.1);
}

export function clampPose(pose: Pose): Pose {
  return {
    ...pose,
    distance: Math.min(Math.max(pose.distance, MIN_DISTANCE), maxDistance(pose)),
    pitch: Math.min(Math.max(pose.pitch, -MAX_PITCH), MAX_PITCH),
    yaw: wrapAngle(pose.yaw),
  };
}

export function basis(pose: Pose): Basis {
  const { pivot, distance, yaw, pitch } = pose;
  const eye = add(pivot, scale({ x: Math.cos(pitch) * Math.sin(yaw), y: Math.sin(pitch), z: Math.cos(pitch) * Math.cos(yaw) }, distance));
  const forward = normalized(sub(pivot, eye));
  const right = normalized(cross(forward, { x: 0, y: 1, z: 0 }));
  const up = cross(right, forward);
  return { eye, forward, right, up };
}

export function focalLength(viewport: Viewport): number {
  return viewport.height / 2 / Math.tan(FOV / 2);
}

export function tierOf(pose: Pose): LabelTier {
  const radii = pose.distance / pose.mapRadius;
  return radii > FAR_TIER ? 'far' : radii >= NEAR_TIER ? 'mid' : 'near';
}

/** Projects world points to the screen for one camera pose. */
export class Projector {
  readonly basis: Basis;
  readonly focal: number;
  readonly cx: number;
  readonly cy: number;

  constructor(
    readonly pose: Pose,
    readonly viewport: Viewport,
  ) {
    this.basis = basis(pose);
    this.focal = focalLength(viewport);
    this.cx = viewport.width / 2;
    this.cy = viewport.height / 2;
  }

  /** Screen x, y and the depth along the view axis; depth <= 0 is behind the camera. */
  project(p: Vec3, out: { x: number; y: number; depth: number }): void {
    const { eye, forward, right, up } = this.basis;
    const dx = p.x - eye.x;
    const dy = p.y - eye.y;
    const dz = p.z - eye.z;
    const depth = dx * forward.x + dy * forward.y + dz * forward.z;
    out.depth = depth;
    if (depth <= 1e-4) {
      out.x = Number.NaN;
      out.y = Number.NaN;
      return;
    }
    const sx = dx * right.x + dy * right.y + dz * right.z;
    const sy = dx * up.x + dy * up.y + dz * up.z;
    out.x = this.cx + (sx / depth) * this.focal;
    out.y = this.cy - (sy / depth) * this.focal;
  }

  /** Pixels per map unit at `depth`. */
  pixelsPerUnit(depth: number): number {
    return this.focal / depth;
  }
}

export function orbit(pose: Pose, dx: number, dy: number): Pose {
  return clampPose({ ...pose, yaw: pose.yaw - dx * ORBIT_SPEED, pitch: pose.pitch + dy * ORBIT_SPEED });
}

export function orbitBy(pose: Pose, dYaw: number, dPitch: number): Pose {
  return clampPose({ ...pose, yaw: pose.yaw + dYaw, pitch: pose.pitch + dPitch });
}

/** Moves the pivot so the focus plane follows the pointer. */
export function pan(pose: Pose, dx: number, dy: number, viewport: Viewport): Pose {
  const { right, up } = basis(pose);
  const unitsPerPixel = pose.distance / focalLength(viewport);
  const pivot = add(sub(pose.pivot, scale(right, dx * unitsPerPixel)), scale(up, dy * unitsPerPixel));
  return { ...pose, pivot };
}

/** The point of the focus plane drawn at screen (x, y). */
export function focusPlanePoint(pose: Pose, x: number, y: number, viewport: Viewport): Vec3 {
  const { right, up } = basis(pose);
  const unitsPerPixel = pose.distance / focalLength(viewport);
  return sub(add(pose.pivot, scale(right, (x - viewport.width / 2) * unitsPerPixel)), scale(up, (y - viewport.height / 2) * unitsPerPixel));
}

/**
 * Zooms by `factor` (over 1 moves closer), keeping the focus-plane point under the anchor
 * where it is on screen: zoom toward the pointer.
 */
export function zoom(pose: Pose, factor: number, viewport: Viewport, anchor?: { x: number; y: number }): Pose {
  if (!(factor > 0) || !Number.isFinite(factor)) return pose;
  const target = Math.min(Math.max(pose.distance / factor, MIN_DISTANCE), maxDistance(pose));
  const applied = pose.distance / target;
  let pivot = pose.pivot;
  if (anchor) {
    const point = focusPlanePoint(pose, anchor.x, anchor.y, viewport);
    pivot = add(pivot, scale(sub(point, pivot), 1 - 1 / applied));
  }
  return { ...pose, pivot, distance: target };
}

/** The centre of the bounding box of the points. */
function boxCentre(points: Vec3[]): Vec3 {
  let lx = Infinity;
  let ly = Infinity;
  let lz = Infinity;
  let hx = -Infinity;
  let hy = -Infinity;
  let hz = -Infinity;
  for (const p of points) {
    lx = Math.min(lx, p.x);
    ly = Math.min(ly, p.y);
    lz = Math.min(lz, p.z);
    hx = Math.max(hx, p.x);
    hy = Math.max(hy, p.y);
    hz = Math.max(hz, p.z);
  }
  return { x: (lx + hx) / 2, y: (ly + hy) / 2, z: (lz + hz) / 2 };
}

/**
 * The pose that frames every point (Vue d'ensemble), keeping the current angles: it fits what
 * the camera sees from those angles, width and height apart.
 */
export function fit(pose: Pose, points: Vec3[], viewport: Viewport, margin = 1.08): Pose {
  if (points.length === 0) return pose;
  const { forward, right, up } = basis(pose);
  const centre = boxCentre(points);
  let lowX = Infinity;
  let lowY = Infinity;
  let highX = -Infinity;
  let highY = -Infinity;
  for (const p of points) {
    const d = sub(p, centre);
    const sx = dot(d, right);
    const sy = dot(d, up);
    lowX = Math.min(lowX, sx);
    lowY = Math.min(lowY, sy);
    highX = Math.max(highX, sx);
    highY = Math.max(highY, sy);
  }
  const pivot = add(centre, add(scale(right, (lowX + highX) / 2), scale(up, (lowY + highY) / 2)));
  const tanVertical = Math.tan(FOV / 2) / margin;
  const tanHorizontal = tanVertical * (Math.max(viewport.width, 1) / Math.max(viewport.height, 1));
  let distance = 0.05 / tanVertical;
  for (const p of points) {
    const d = sub(p, pivot);
    const needed = Math.max(Math.abs(dot(d, right)) / tanHorizontal, Math.abs(dot(d, up)) / tanVertical) - dot(d, forward);
    distance = Math.max(distance, needed);
  }
  const fitDistance = points.length > 1 ? Math.max(pose.fitDistance, distance) : pose.fitDistance;
  return clampPose({ ...pose, pivot, distance, fitDistance });
}

/** The pose that puts `point` at the pivot, in the near tier (fly-to). */
export function flyTo(pose: Pose, point: Vec3): Pose {
  return clampPose({ ...pose, pivot: point, distance: Math.min(pose.distance, FLY_TO_RADII * pose.mapRadius) });
}

export function easeInOut(t: number): number {
  return t < 0.5 ? 4 * t * t * t : 1 - (-2 * t + 2) ** 3 / 2;
}

/**
 * The pose between `a` (t = 0) and `b` (t = 1), eased: pivot and distance move together
 * (distance in log space, so the zoom feels even), angles take the short way round.
 */
export function interpolate(a: Pose, b: Pose, t: number): Pose {
  const e = easeInOut(Math.min(Math.max(t, 0), 1));
  return clampPose({
    pivot: add(a.pivot, scale(sub(b.pivot, a.pivot), e)),
    distance: Math.exp(Math.log(a.distance) + (Math.log(b.distance) - Math.log(a.distance)) * e),
    yaw: a.yaw + wrapAngle(b.yaw - a.yaw) * e,
    pitch: a.pitch + (b.pitch - a.pitch) * e,
    mapRadius: b.mapRadius,
    fitDistance: Math.max(a.fitDistance, b.fitDistance),
  });
}
