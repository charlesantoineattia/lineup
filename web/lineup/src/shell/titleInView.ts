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
          (h1) => !h1.classList.contains('visually-hidden') && names(h1.textContent ?? '', title),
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
    // A title's words may arrive in a text node of their own, after its h1.
    mutations.observe(root, { childList: true, characterData: true, subtree: true });
    return () => {
      cancelAnimationFrame(frame);
      mutations.disconnect();
      observer.disconnect();
    };
  }, [content, title]);
  return inView;
}

const normalise = (text: string) => text.replace(/\s+/g, ' ').trim().toLocaleLowerCase();

/**
 * Whether an h1 reading `text` is the screen's title for the place `title`: the title itself,
 * or the title then a qualifier ("Rappels Perso" under "Rappels"), never a longer word that
 * starts the same ("Sportif du matin" is not "Sport").
 */
export function names(text: string, title: string): boolean {
  const heading = normalise(text);
  const place = normalise(title);
  return heading === place || (heading.startsWith(place) && /^[\s·:,–—(-]/.test(heading.slice(place.length)));
}

/**
 * The page before this one in this tab's history, as the router moved through it (a push adds
 * a page, a replace changes the last, going back or forward lands on a page met before); null
 * when there is none this session knows (opened by a link, reloaded, or moved by the
 * browser's Back or Forward to a page this session never met: then where navigate(-1) leads
 * is unknown, and the screen's own list is the honest way back).
 */
export function useCameFromTrail(label: string, place: string | undefined): CameFrom | null {
  const location = useLocation();
  const type = useNavigationType();
  const trail = useRef<(Omit<CameFrom, 'samePlace'> & { key: string; place: string | undefined })[]>([]);
  const here = location.pathname + location.search;
  const pages = trail.current;
  const page = { key: location.key, to: here, label, place };
  const known = pages.findIndex((entry) => entry.key === location.key);
  if (known >= 0) {
    pages.length = known + 1;
    pages[known] = page;
  } else if (type === 'POP') {
    // Back or Forward to a page never met (after a reload): what lies behind it is unknown.
    pages.length = 0;
    pages.push(page);
  } else if (type === 'REPLACE' && pages.length > 0) {
    pages[pages.length - 1] = page;
  } else {
    pages.push(page);
  }
  const before = pages.length > 1 ? pages[pages.length - 2]! : null;
  return before && before.to !== here
    ? { to: before.to, label: before.label, samePlace: before.place !== undefined && before.place === place }
    : null;
}
