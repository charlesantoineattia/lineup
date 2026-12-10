/**
 * Motion that follows the person's "reduce motion" setting (DESIGN §13.1): a scroll the app
 * starts jumps instead of gliding when they asked for less motion (#173, U17).
 */

export function prefersReducedMotion(): boolean {
  return typeof window !== 'undefined' && typeof window.matchMedia === 'function' && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
}

/** `behavior` for scrollTo / scrollIntoView: smooth, unless motion is reduced. */
export function scrollBehavior(): ScrollBehavior {
  return prefersReducedMotion() ? 'auto' : 'smooth';
}
