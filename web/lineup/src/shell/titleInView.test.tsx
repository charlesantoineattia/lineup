import { act, render, screen, waitFor } from '@testing-library/react';
import { useRef } from 'react';
import { createMemoryRouter, RouterProvider, useLocation } from 'react-router';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { names, useCameFromTrail, useTitleInView } from './titleInView';

function Probe() {
  const location = useLocation();
  const before = useCameFromTrail(location.pathname.slice(1).toUpperCase(), location.pathname.slice(1, 2));
  return <p data-testid="before">{before ? `${before.label} ${before.to} ${before.samePlace}` : 'none'}</p>;
}

function trail(initialEntries: string[], initialIndex?: number) {
  const router = createMemoryRouter([{ path: '*', element: <Probe /> }], { initialEntries, initialIndex });
  render(<RouterProvider router={router} />);
  return router;
}

const before = () => screen.getByTestId('before').textContent;

describe('useCameFromTrail', () => {
  it('names the page before, and trims the trail on Back', async () => {
    const router = trail(['/a1']);
    await act(() => router.navigate('/b1'));
    expect(before()).toBe('A1 /a1 false');
    await act(() => router.navigate('/b2'));
    expect(before()).toBe('B1 /b1 true');
    await act(() => router.navigate(-1));
    expect(before()).toBe('A1 /a1 false');
  });

  it('knows nothing behind a page Back reached that this session never met', async () => {
    // Reloaded on /b1: /a1 is in the tab's history but not in the trail.
    const router = trail(['/a1', '/b1'], 1);
    expect(before()).toBe('none');
    await act(() => router.navigate(-1));
    expect(router.state.location.pathname).toBe('/a1');
    expect(before()).toBe('none');
  });
});

describe('names', () => {
  it('matches the title and a qualified title, never a longer word', () => {
    expect(names('  Sport ', 'Sport')).toBe(true);
    expect(names('Rappels Perso', 'Rappels')).toBe(true);
    expect(names('Sportif du matin', 'Sport')).toBe(false);
    expect(names('Pull requests', 'Sport')).toBe(false);
  });
});

describe('useTitleInView', () => {
  afterEach(() => vi.unstubAllGlobals());

  it('finds the title whose words arrive after its h1, and only the title', async () => {
    const observed: Element[] = [];
    vi.stubGlobal(
      'IntersectionObserver',
      class {
        observe(element: Element) {
          observed.push(element);
        }
        unobserve() {}
        disconnect() {}
      },
    );
    function Screen() {
      const content = useRef<HTMLElement>(null);
      useTitleInView(content, 'Sport');
      return (
        <main ref={content}>
          <h1 id="other">Sportif du matin</h1>
          <h1 id="title">{''}</h1>
        </main>
      );
    }
    render(<Screen />);
    expect(observed).toEqual([]);
    const title = document.getElementById('title')!;
    title.append(document.createTextNode(''));
    expect(observed).toEqual([]);
    title.lastChild!.textContent = 'Sport';
    await waitFor(() => expect(observed).toEqual([title]));
  });
});
