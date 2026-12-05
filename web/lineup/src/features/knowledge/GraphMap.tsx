/**
 * The 3D map's canvas and its camera (DESIGN §7.12.4, §7.12.6). Everything that moves per
 * frame stays out of React: the pose, the animations, the inertia and the drawing live in
 * refs, and a frame is drawn only when something changed. Mouse: drag to orbit, Alt, Shift,
 * right or middle drag to pan, wheel or Ctrl + wheel to zoom toward the pointer; a trackpad's
 * two-finger scroll pans and its pinch zooms. Keyboard, with the map focused: arrows orbit by
 * 15°, Shift + arrows pan, + and − zoom, 0 frames everything, F flies to the selection,
 * ] and [ walk its neighbours, Return opens the one reached, Esc deselects.
 */

import { useEffect, useMemo, useRef, type KeyboardEvent, type RefObject } from 'react';
import {
  fit,
  flyTo,
  interpolate,
  KEY_STEP,
  makePose,
  orbit,
  orbitBy,
  pan,
  Projector,
  zoom,
  type Pose,
  type Viewport,
} from './camera';
import { nodeColors, type ColorMode, type LinkMode, type MapTheme } from './colors';
import type { KnowledgeGraph } from './model';
import { drawScene, hitTest, newFrame, type Frame, type Scene } from './renderer';

export interface MapHandle {
  zoomIn: () => void;
  zoomOut: () => void;
  overview: () => void;
  flyTo: (index: number) => void;
  frame: (indices: number[]) => void;
}

export interface GraphMapProps {
  graph: KnowledgeGraph;
  theme: MapTheme;
  colorMode: ColorMode;
  linkMode: LinkMode;
  visible: Uint8Array;
  selected: number;
  focused: number;
  hits: number[] | null;
  reducedMotion: boolean;
  label: string;
  describedBy?: string;
  handle: RefObject<MapHandle | null>;
  onSelect: (index: number) => void;
  onGroup: (id: string) => void;
  onKey?: (key: 'next' | 'previous' | 'open' | 'escape') => void;
}

const FLY_MS = 450;
const SETTLE_MS = 500;
const ZOOM_STEP = 1.25;

interface Animation {
  from: Pose;
  to: Pose;
  start: number;
  duration: number;
}

export function GraphMap(props: GraphMapProps) {
  const { graph, theme, colorMode, linkMode, visible, selected, focused, hits } = props;
  const canvasRef = useRef<HTMLCanvasElement | null>(null);
  const viewportRef = useRef<Viewport>({ width: 0, height: 0 });
  const poseRef = useRef<Pose>(makePose(graph.mapRadius));
  const frameRef = useRef<Frame>(newFrame(graph.count));
  const hoveredRef = useRef(-1);
  const animationRef = useRef<Animation | null>(null);
  const velocityRef = useRef({ yaw: 0, pitch: 0, x: 0, y: 0 });
  const rafRef = useRef(0);
  const placedRef = useRef(false);
  const propsRef = useRef(props);
  propsRef.current = props;

  const colors = useMemo(() => nodeColors(graph, colorMode, theme), [graph, colorMode, theme]);

  const sceneRef = useRef<Scene | null>(null);
  sceneRef.current = { graph, colors, visible, selected, hovered: hoveredRef.current, focused, linkMode, theme, hits };

  const draw = () => {
    rafRef.current = 0;
    const canvas = canvasRef.current;
    const scene = sceneRef.current;
    const viewport = viewportRef.current;
    if (!canvas || !scene || viewport.width === 0 || viewport.height === 0) return;
    let again = false;
    const animation = animationRef.current;
    if (animation) {
      const t = (performance.now() - animation.start) / animation.duration;
      poseRef.current = interpolate(animation.from, animation.to, t);
      if (t >= 1) animationRef.current = null;
      else again = true;
    } else {
      const v = velocityRef.current;
      if (Math.abs(v.yaw) + Math.abs(v.pitch) > 1e-4 || Math.abs(v.x) + Math.abs(v.y) > 0.05) {
        poseRef.current = pan(orbitBy(poseRef.current, v.yaw, v.pitch), v.x, v.y, viewport);
        v.yaw *= 0.9;
        v.pitch *= 0.9;
        v.x *= 0.9;
        v.y *= 0.9;
        again = true;
      }
    }
    if (frameRef.current.xs.length !== scene.graph.count) frameRef.current = newFrame(scene.graph.count);
    const ctx = canvas.getContext('2d');
    if (ctx) {
      const dpr = window.devicePixelRatio || 1;
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    }
    drawScene(ctx, { ...scene, hovered: hoveredRef.current }, new Projector(poseRef.current, viewport), frameRef.current);
    if (again) rafRef.current = requestAnimationFrame(draw);
  };

  const requestDraw = () => {
    if (!rafRef.current) rafRef.current = requestAnimationFrame(draw);
  };

  const moveTo = (to: Pose, duration = FLY_MS) => {
    velocityRef.current = { yaw: 0, pitch: 0, x: 0, y: 0 };
    if (propsRef.current.reducedMotion) {
      animationRef.current = null;
      poseRef.current = to;
    } else {
      animationRef.current = { from: poseRef.current, to, start: performance.now(), duration };
    }
    requestDraw();
  };

  const visiblePoints = (indices?: number[]) => {
    const { graph: g, visible: v } = propsRef.current;
    const list = indices ?? g.nodes.map((_, i) => i).filter((i) => v[i]);
    const points = list.map((i) => g.positions[i]!).filter(Boolean);
    return points.length > 0 ? points : g.positions;
  };

  const api: MapHandle = {
    zoomIn: () => moveTo(zoom(poseRef.current, ZOOM_STEP, viewportRef.current), 200),
    zoomOut: () => moveTo(zoom(poseRef.current, 1 / ZOOM_STEP, viewportRef.current), 200),
    overview: () => moveTo(fit(poseRef.current, visiblePoints(), viewportRef.current)),
    flyTo: (index) => {
      const p = propsRef.current.graph.positions[index];
      if (p) moveTo(flyTo(poseRef.current, p));
    },
    frame: (indices) => {
      if (indices.length === 1) api.flyTo(indices[0]!);
      else if (indices.length > 1) moveTo(fit(poseRef.current, visiblePoints(indices), viewportRef.current));
    },
  };
  props.handle.current = api;

  // A new graph keeps the camera; only the first one is framed, once, with a short settle.
  useEffect(() => {
    poseRef.current = { ...poseRef.current, mapRadius: Math.max(graph.mapRadius, 0.1) };
    requestDraw();
  }, [graph]);

  useEffect(() => {
    requestDraw();
  });

  useEffect(() => {
    const canvas = canvasRef.current;
    if (!canvas) return;
    const resize = () => {
      const rect = canvas.getBoundingClientRect();
      const dpr = window.devicePixelRatio || 1;
      viewportRef.current = { width: rect.width, height: rect.height };
      canvas.width = Math.max(1, Math.round(rect.width * dpr));
      canvas.height = Math.max(1, Math.round(rect.height * dpr));
      if (rect.width > 0 && rect.height > 0 && !placedRef.current) {
        placedRef.current = true;
        const fitted = fit(poseRef.current, visiblePoints(), viewportRef.current);
        if (propsRef.current.reducedMotion) {
          poseRef.current = fitted;
        } else {
          // The first appearance settles from 1.15× of the fit distance.
          poseRef.current = { ...fitted, distance: fitted.distance * 1.15 };
          animationRef.current = { from: poseRef.current, to: fitted, start: performance.now(), duration: SETTLE_MS };
        }
        if (propsRef.current.selected >= 0) api.flyTo(propsRef.current.selected);
      }
      requestDraw();
    };
    resize();
    if (typeof ResizeObserver === 'undefined') return;
    const observer = new ResizeObserver(resize);
    observer.observe(canvas);
    return () => observer.disconnect();
  }, []);

  useEffect(() => () => cancelAnimationFrame(rafRef.current), []);

  // Pointer gestures.
  useEffect(() => {
    const canvas = canvasRef.current;
    if (!canvas) return;
    let drag: { id: number; x: number; y: number; mode: 'orbit' | 'pan'; moved: boolean; t: number } | null = null;

    const local = (event: { clientX: number; clientY: number }) => {
      const rect = canvas.getBoundingClientRect();
      return { x: event.clientX - rect.left, y: event.clientY - rect.top };
    };
    const hit = (x: number, y: number) => {
      const scene = sceneRef.current;
      return scene ? hitTest({ ...scene, hovered: hoveredRef.current }, frameRef.current, x, y) : null;
    };

    const onDown = (event: PointerEvent) => {
      if (event.button !== 0 && event.button !== 1 && event.button !== 2) return;
      canvas.setPointerCapture?.(event.pointerId);
      animationRef.current = null;
      velocityRef.current = { yaw: 0, pitch: 0, x: 0, y: 0 };
      const { x, y } = local(event);
      const mode = event.altKey || event.shiftKey || event.button !== 0 ? 'pan' : 'orbit';
      drag = { id: event.pointerId, x, y, mode, moved: false, t: performance.now() };
    };
    const onMove = (event: PointerEvent) => {
      const { x, y } = local(event);
      if (drag && drag.id === event.pointerId) {
        const dx = x - drag.x;
        const dy = y - drag.y;
        if (!drag.moved && Math.hypot(dx, dy) < 3) return;
        drag.moved = true;
        const now = performance.now();
        const dt = Math.max(now - drag.t, 1);
        if (drag.mode === 'orbit') {
          poseRef.current = orbit(poseRef.current, dx, dy);
          velocityRef.current = { yaw: ((-dx * 0.008) / dt) * 16, pitch: ((dy * 0.008) / dt) * 16, x: 0, y: 0 };
        } else {
          poseRef.current = pan(poseRef.current, dx, dy, viewportRef.current);
          velocityRef.current = { yaw: 0, pitch: 0, x: (dx / dt) * 16, y: (dy / dt) * 16 };
        }
        drag.x = x;
        drag.y = y;
        drag.t = now;
        canvas.style.cursor = 'grabbing';
        requestDraw();
        return;
      }
      const found = hit(x, y);
      const index = found && found.node >= 0 ? found.node : -1;
      canvas.style.cursor = found ? 'pointer' : 'grab';
      if (index !== hoveredRef.current) {
        hoveredRef.current = index;
        requestDraw();
      }
    };
    const onUp = (event: PointerEvent) => {
      if (!drag || drag.id !== event.pointerId) return;
      const wasClick = !drag.moved;
      drag = null;
      canvas.style.cursor = 'grab';
      if (wasClick) {
        velocityRef.current = { yaw: 0, pitch: 0, x: 0, y: 0 };
        if (event.button !== 0) return;
        const { x, y } = local(event);
        const found = hit(x, y);
        if (found?.group) propsRef.current.onGroup(found.group);
        else propsRef.current.onSelect(found ? found.node : -1);
      } else {
        // Light inertia after a drag, none under Reduce Motion.
        if (propsRef.current.reducedMotion) velocityRef.current = { yaw: 0, pitch: 0, x: 0, y: 0 };
        requestDraw();
      }
    };
    const onLeave = () => {
      if (hoveredRef.current !== -1) {
        hoveredRef.current = -1;
        requestDraw();
      }
    };
    const onDoubleClick = (event: MouseEvent) => {
      const { x, y } = local(event);
      const found = hit(x, y);
      if (found && found.node >= 0) api.flyTo(found.node);
      else if (!found) api.overview();
    };
    const onWheel = (event: WheelEvent) => {
      event.preventDefault();
      animationRef.current = null;
      const anchor = local(event);
      const lines = event.deltaMode === 1 ? 33 : event.deltaMode === 2 ? 400 : 1;
      const dx = event.deltaX * lines;
      const dy = event.deltaY * lines;
      // A pinch arrives as Ctrl + wheel; a mouse wheel moves by whole notches with no x.
      const mouseWheel = event.deltaMode !== 0 || (dx === 0 && Math.abs(dy) >= 50 && Number.isInteger(dy));
      if (event.ctrlKey || event.metaKey) {
        poseRef.current = zoom(poseRef.current, Math.exp(-dy * 0.01), viewportRef.current, anchor);
      } else if (mouseWheel) {
        poseRef.current = zoom(poseRef.current, Math.exp(-dy * 0.0015), viewportRef.current, anchor);
      } else {
        poseRef.current = pan(poseRef.current, -dx, -dy, viewportRef.current);
      }
      requestDraw();
    };
    const onContextMenu = (event: MouseEvent) => event.preventDefault();

    canvas.addEventListener('pointerdown', onDown);
    canvas.addEventListener('pointermove', onMove);
    canvas.addEventListener('pointerup', onUp);
    canvas.addEventListener('pointercancel', onUp);
    canvas.addEventListener('pointerleave', onLeave);
    canvas.addEventListener('dblclick', onDoubleClick);
    canvas.addEventListener('wheel', onWheel, { passive: false });
    canvas.addEventListener('contextmenu', onContextMenu);
    return () => {
      canvas.removeEventListener('pointerdown', onDown);
      canvas.removeEventListener('pointermove', onMove);
      canvas.removeEventListener('pointerup', onUp);
      canvas.removeEventListener('pointercancel', onUp);
      canvas.removeEventListener('pointerleave', onLeave);
      canvas.removeEventListener('dblclick', onDoubleClick);
      canvas.removeEventListener('wheel', onWheel);
      canvas.removeEventListener('contextmenu', onContextMenu);
    };
  }, []);

  const onKeyDown = (event: KeyboardEvent<HTMLCanvasElement>) => {
    const viewport = viewportRef.current;
    const pose = poseRef.current;
    const step = 40;
    let next: Pose | null = null;
    switch (event.key) {
      case 'ArrowLeft':
        next = event.shiftKey ? pan(pose, step, 0, viewport) : orbitBy(pose, KEY_STEP, 0);
        break;
      case 'ArrowRight':
        next = event.shiftKey ? pan(pose, -step, 0, viewport) : orbitBy(pose, -KEY_STEP, 0);
        break;
      case 'ArrowUp':
        next = event.shiftKey ? pan(pose, 0, step, viewport) : orbitBy(pose, 0, KEY_STEP);
        break;
      case 'ArrowDown':
        next = event.shiftKey ? pan(pose, 0, -step, viewport) : orbitBy(pose, 0, -KEY_STEP);
        break;
      case '+':
      case '=':
        api.zoomIn();
        break;
      case '-':
      case '−':
        api.zoomOut();
        break;
      case '0':
        api.overview();
        break;
      case 'f':
      case 'F':
        if (props.selected >= 0) api.flyTo(props.selected);
        break;
      case ']':
        props.onKey?.('next');
        break;
      case '[':
        props.onKey?.('previous');
        break;
      case 'Enter':
        props.onKey?.('open');
        break;
      case 'Escape':
        props.onKey?.('escape');
        break;
      default:
        return;
    }
    event.preventDefault();
    event.stopPropagation();
    if (next) moveTo(next, 150);
  };

  return (
    <canvas
      ref={canvasRef}
      className="kmap__canvas"
      tabIndex={0}
      role="application"
      aria-label={props.label}
      aria-describedby={props.describedBy}
      onKeyDown={onKeyDown}
      data-testid="knowledge-canvas"
    />
  );
}
