import { describe, expect, it } from 'vitest';
import { fit, flyTo, interpolate, makePose, MIN_DISTANCE, Projector, tierOf, zoom, focusPlanePoint, type Viewport } from './camera';
import { FALLBACK_THEME } from './colors';
import { KnowledgeGraph } from './model';
import { chooseLabels, hitTest, MAX_LABELS, newFrame, nodeRadius, projectScene, truncate, type Scene } from './renderer';
import { graphFixture } from './testing';

const viewport: Viewport = { width: 800, height: 600 };
const graph = new KnowledgeGraph(graphFixture().graph);

function scene(change: Partial<Scene> = {}): Scene {
  return {
    graph,
    colors: graph.nodes.map(() => '#000'),
    visible: new Uint8Array(graph.count).fill(1),
    selected: -1,
    hovered: -1,
    focused: -1,
    linkMode: 'links',
    theme: FALLBACK_THEME,
    hits: null,
    ...change,
  };
}

function project(pose = fit(makePose(graph.mapRadius), graph.positions, viewport), change: Partial<Scene> = {}) {
  const s = scene(change);
  const projector = new Projector(pose, viewport);
  const frame = newFrame(graph.count);
  projectScene(s, projector, frame);
  frame.labels = chooseLabels(s, projector, frame);
  return { s, projector, frame, pose };
}

describe('the camera', () => {
  it('draws the pivot at the centre of the screen', () => {
    const pose = { ...makePose(1), pivot: { x: 0.2, y: -0.1, z: 0.3 } };
    const out = { x: 0, y: 0, depth: 0 };
    new Projector(pose, viewport).project(pose.pivot, out);
    expect(out.x).toBeCloseTo(400);
    expect(out.y).toBeCloseTo(300);
    expect(out.depth).toBeCloseTo(pose.distance);
  });

  it('frames every point (Vue d’ensemble)', () => {
    const pose = fit(makePose(graph.mapRadius), graph.positions, viewport);
    const projector = new Projector(pose, viewport);
    const out = { x: 0, y: 0, depth: 0 };
    for (const p of graph.positions) {
      projector.project(p, out);
      expect(out.x).toBeGreaterThanOrEqual(-1);
      expect(out.x).toBeLessThanOrEqual(801);
      expect(out.y).toBeGreaterThanOrEqual(-1);
      expect(out.y).toBeLessThanOrEqual(601);
    }
    expect(tierOf(pose)).toBe('far');
  });

  it('zooms toward the pointer, keeping the point under it in place, within its limits', () => {
    const pose = makePose(1);
    const anchor = { x: 600, y: 150 };
    const before = focusPlanePoint(pose, anchor.x, anchor.y, viewport);
    const closer = zoom(pose, 2, viewport, anchor);
    expect(closer.distance).toBeCloseTo(pose.distance / 2);
    const out = { x: 0, y: 0, depth: 0 };
    new Projector(closer, viewport).project(before, out);
    expect(out.x).toBeCloseTo(anchor.x, 3);
    expect(out.y).toBeCloseTo(anchor.y, 3);
    expect(zoom(pose, 1000, viewport).distance).toBe(MIN_DISTANCE);
  });

  it('flies to a fiche in the near tier, and eases between two poses', () => {
    const pose = fit(makePose(graph.mapRadius), graph.positions, viewport);
    const landed = flyTo(pose, graph.positions[0]!);
    expect(landed.pivot).toEqual(graph.positions[0]);
    expect(tierOf(landed)).toBe('near');
    expect(interpolate(pose, landed, 0).distance).toBeCloseTo(pose.distance);
    expect(interpolate(pose, landed, 1).distance).toBeCloseTo(landed.distance);
    const half = interpolate(pose, landed, 0.5).distance;
    expect(half).toBeLessThan(pose.distance);
    expect(half).toBeGreaterThan(landed.distance);
  });
});

describe('the drawing', () => {
  it('sizes nodes by weight between 4 and 22 px', () => {
    expect(nodeRadius(0, 10)).toBe(4);
    expect(nodeRadius(1, 100_000)).toBe(22);
    expect(nodeRadius(1, 400)).toBeGreaterThan(nodeRadius(0, 400));
    const short = truncate('A title that is far longer than twenty-eight characters');
    expect(short.length).toBeLessThanOrEqual(28);
    expect(short.endsWith('…')).toBe(true);
    expect(truncate('Short')).toBe('Short');
  });

  it('labels the groups from far away, and the fiches near the centre close up', () => {
    const far = project();
    expect(far.frame.labels.length).toBeGreaterThan(0);
    expect(far.frame.labels.every((label) => label.group !== null)).toBe(true);

    const near = project(flyTo(far.pose, graph.positions[0]!));
    expect(near.frame.labels.length).toBeGreaterThan(0);
    expect(near.frame.labels.length).toBeLessThanOrEqual(MAX_LABELS);
    expect(near.frame.labels.every((label) => label.node >= 0)).toBe(true);
  });

  it('always labels the selection, and never overlaps two labels', () => {
    const { frame } = project(undefined, { selected: 5 });
    expect(frame.labels[0]!.node).toBe(5);
    const boxes = frame.labels.slice(1);
    for (let a = 0; a < boxes.length; a += 1) {
      for (let b = a + 1; b < boxes.length; b += 1) {
        const x = boxes[a]!;
        const y = boxes[b]!;
        const overlap = x.x < y.x + y.w && x.x + x.w > y.x && x.y < y.y + y.h && x.y + x.h > y.y;
        expect(overlap).toBe(false);
      }
    }
  });

  it('labels only the hits while searching, best first', () => {
    const hits = [3, 4, 5, 40, 80];
    const { frame } = project(undefined, { hits });
    const labelled = frame.labels.map((label) => label.node);
    expect(labelled[0]).toBe(3);
    expect(labelled.every((node) => hits.includes(node))).toBe(true);
  });

  it('hits the node under the pointer, never a ghost', () => {
    const { s, frame, projector } = project(flyTo(fit(makePose(graph.mapRadius), graph.positions, viewport), graph.positions[0]!));
    frame.labels = [];
    const x = frame.xs[0]!;
    const y = frame.ys[0]!;
    expect(x).toBeCloseTo(400);
    expect(hitTest(s, frame, x + 1, y)?.node).toBe(0);
    const ghosts = new Uint8Array(graph.count).fill(1);
    ghosts[0] = 0;
    const result = hitTest({ ...s, visible: ghosts }, frame, x, y);
    expect(result?.node).not.toBe(0);
    expect(hitTest(s, frame, -500, -500)).toBeNull();
    expect(projector.viewport).toBe(viewport);
  });
});
