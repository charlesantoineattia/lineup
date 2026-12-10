import { useEffect, useRef, useState, type RefObject } from 'react';
import { useLocation, useNavigationType } from 'react-router';
import type { CameFrom } from '../shared/cameFrom';

/**
 * Whether the screen's own large title, the h1 that names `title` ("Pull requests", "Rappels
 * Perso" under "Rappels"), is in view in `content`. The toolbar shows the place's name only
 * once that title has scrolled away, so the two never say the same thing one under the other
 * (U29 of the 2026-12 audit, the iPhone's large title).
 */
export function useTitleInView(content: RefObject<HTMLElement | null>, title: string | undefined): boolean {
  const [inView, setInView] = useState(false);
  useEffect(() => {
    const root = content.current;
    if (!root || !title || typeof IntersectionObserver === 'undefined') {
      setInView(false);
      return;
    }
    let watched: Element | null = null;
    const observer = new IntersectionObserver((entries) => setInView(entries.some((entry) => entry.isIntersecting)), { root });
    const find = () => {
      const heading =
        Array.from(root.querySelectorAll('h1')).find(
          (h1) => !h1.classList.contains('visually-hidden') && (h1.textContent ?? '').trim().startsWith(title),
        ) ?? null;
      if (heading === watched) return;
      if (watched) observer.unobserve(watched);
      watched = heading;
      if (heading) observer.observe(heading);
      else setInView(false);
    };
    let frame = 0;
    const later = () => {
      if (!frame) frame = requestAnimationFrame(() => ((frame = 0), find()));
    };
    find();
    const mutations = new MutationObserver(later);
    mutations.observe(root, { childList: true, subtree: true });
    return () => {
      cancelAnimationFrame(frame);
      mutations.disconnect();
      observer.disconnect();
    };
  }, [content, title]);
  return inView;
}

/**
 * The page before this one in this tab's history, as the router moved through it (a push adds
 * a page, a replace changes the last, going back or forward lands on a page met before); null
 * when there is none this session knows (opened by a link, reloaded).
 */
export function useCameFromTrail(label: string): CameFrom | null {
  const location = useLocation();
  const type = useNavigationType();
  const trail = useRef<(CameFrom & { key: string })[]>([]);
  const here = location.pathname + location.search;
  const pages = trail.current;
  const page = { key: location.key, to: here, label };
  const known = pages.findIndex((entry) => entry.key === location.key);
  if (known >= 0) {
    pages.length = known + 1;
    pages[known] = page;
  } else if (type === 'REPLACE' && pages.length > 0) {
    pages[pages.length - 1] = page;
  } else {
    pages.push(page);
  }
  const before = pages.length > 1 ? pages[pages.length - 2]! : null;
  return before && before.to !== here ? { to: before.to, label: before.label } : null;
}
