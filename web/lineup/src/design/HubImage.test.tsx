import { act, render } from '@testing-library/react';
import { afterEach, beforeEach, expect, it, vi } from 'vitest';

const useHubImage = vi.fn((_path: string | null, _options: { enabled: boolean }) => ({
  url: null as string | null,
  failed: false,
  retry: () => {},
}));
vi.mock('../api/images', () => ({ useHubImage: (path: string | null, options: { enabled: boolean }) => useHubImage(path, options) }));

const { HubImage } = await import('./HubImage');

let observed: Element[] = [];
let notify: ((entries: { isIntersecting: boolean }[]) => void) | null = null;

beforeEach(() => {
  observed = [];
  notify = null;
  useHubImage.mockClear();
  vi.stubGlobal(
    'IntersectionObserver',
    class {
      constructor(callback: (entries: { isIntersecting: boolean }[]) => void) {
        notify = callback;
      }
      observe(element: Element) {
        observed.push(element);
      }
      disconnect() {}
      unobserve() {}
    },
  );
});

afterEach(() => vi.unstubAllGlobals());

it('watches the well even when it mounts after the first render, and loads once near', () => {
  const view = render(<HubImage path={null} alt="" />);
  expect(observed).toEqual([]);
  view.rerender(<HubImage path="/images/a.jpg" alt="" />);
  const well = view.container.querySelector('.hub-image--loading');
  expect(well).not.toBeNull();
  expect(observed).toEqual([well]);
  expect(useHubImage).toHaveBeenLastCalledWith('/images/a.jpg', { enabled: false });
  act(() => notify!([{ isIntersecting: true }]));
  expect(useHubImage).toHaveBeenLastCalledWith('/images/a.jpg', { enabled: true });
});
