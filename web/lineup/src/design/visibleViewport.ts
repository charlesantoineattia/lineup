import { useEffect, type RefObject } from 'react';

/**
 * Keeps `--visible-top` and `--visible-height` on `element` at the part of the page the
 * keyboard leaves visible (`window.visualViewport`), so a phone sheet sized with them keeps its
 * top bar, and the action in it, in view while a field is being typed in (D4). Without the
 * API the variables stay unset and the sheet fills the window.
 */
export function useVisibleViewport(element: RefObject<HTMLElement | null>): void {
  useEffect(() => {
    const viewport = window.visualViewport;
    const node = element.current;
    if (!viewport || !node) return;
    const update = () => {
      node.style.setProperty('--visible-top', `${viewport.offsetTop}px`);
      node.style.setProperty('--visible-height', `${viewport.height}px`);
    };
    update();
    viewport.addEventListener('resize', update);
    viewport.addEventListener('scroll', update);
    return () => {
      viewport.removeEventListener('resize', update);
      viewport.removeEventListener('scroll', update);
    };
  }, [element]);
}
