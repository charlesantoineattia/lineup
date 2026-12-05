/** The hub's kb fixtures for Savoir's tests, and a canvas context jsdom does not have. */

import { vi } from 'vitest';
import kbGraph from '../../test/responses/kb-graph.json';
import kbNote from '../../test/responses/kb-note.json';
import type { KBGraphResponse, KBNoteDetail } from '../../api/kb';

export function graphFixture(): KBGraphResponse {
  return JSON.parse(JSON.stringify(kbGraph)) as KBGraphResponse;
}

export function noteFixture(): KBNoteDetail {
  return JSON.parse(JSON.stringify(kbNote)) as KBNoteDetail;
}

/** The fixture with its first `count` fiches moved to the assistant's root, as `assistant/facts` notes are. */
export function withAssistantFacts(response: KBGraphResponse, count: number): KBGraphResponse {
  response.graph.nodes.slice(0, count).forEach((node) => {
    node.root = 'assistant';
    node.folder = 'facts';
    node.project = 'assistant';
  });
  return response;
}

/** A 2D context that records nothing: enough for the renderer to run in jsdom. */
export function mockCanvas(size = { width: 800, height: 600 }): void {
  const noop = () => undefined;
  const gradient = { addColorStop: noop };
  const context = new Proxy(
    {},
    {
      get(_target, key) {
        if (key === 'measureText') return (text: string) => ({ width: text.length * 6 });
        if (key === 'createRadialGradient' || key === 'createLinearGradient') return () => gradient;
        return noop;
      },
      set: () => true,
    },
  );
  vi.stubGlobal('requestAnimationFrame', (callback: FrameRequestCallback) => window.setTimeout(() => callback(performance.now()), 16));
  vi.stubGlobal('cancelAnimationFrame', (id: number) => window.clearTimeout(id));
  vi.spyOn(HTMLCanvasElement.prototype, 'getContext').mockImplementation(() => context as unknown as CanvasRenderingContext2D);
  vi.spyOn(HTMLCanvasElement.prototype, 'getBoundingClientRect').mockImplementation(
    () =>
      ({
        x: 0,
        y: 0,
        left: 0,
        top: 0,
        width: size.width,
        height: size.height,
        right: size.width,
        bottom: size.height,
        toJSON: noop,
      }) as DOMRect,
  );
}
