/**
 * An image of the hub (guide image, meal photo), loaded with the token. Meanwhile a quiet well
 * that takes the image's box (the caller's class sizes both), so nothing moves when it lands;
 * it loads only once near the screen; a failed one says so and offers to try again (#173, U43).
 */

import { useEffect, useRef, useState, type ImgHTMLAttributes, type RefObject } from 'react';
import { useHubImage } from '../api/images';
import { commonCopy } from '../shared/copy';
import { Icon } from './Icon';

/** Whether the element is within a screen of the viewport (always, without an observer). */
function useNearScreen<T extends Element>(): [RefObject<T | null>, boolean] {
  const ref = useRef<T>(null);
  const [near, setNear] = useState(() => typeof IntersectionObserver === 'undefined');
  useEffect(() => {
    if (near || !ref.current) return;
    const observer = new IntersectionObserver(
      (entries) => {
        if (entries.some((entry) => entry.isIntersecting)) setNear(true);
      },
      { rootMargin: '100% 0px' },
    );
    observer.observe(ref.current);
    return () => observer.disconnect();
  }, [near]);
  return [ref, near];
}

export function HubImage({
  path,
  alt,
  className,
  ...rest
}: { path: string | null; alt: string } & Omit<ImgHTMLAttributes<HTMLImageElement>, 'src' | 'alt'>) {
  const [well, near] = useNearScreen<HTMLSpanElement>();
  const { url, failed, retry } = useHubImage(path, { enabled: near });
  const classes = (state?: string) => ['hub-image', state, className].filter(Boolean).join(' ');
  if (!path) return null;
  if (failed) {
    return (
      <button type="button" className={classes('hub-image--failed')} onClick={retry} aria-label={`${commonCopy.imageFailed}. ${commonCopy.retry}`}>
        <Icon name="refresh" size={16} />
        <span className="hub-image__failed-text" aria-hidden="true">{`${commonCopy.imageFailed} · ${commonCopy.retry}`}</span>
      </button>
    );
  }
  if (!url) return <span ref={well} className={classes('hub-image--loading')} aria-hidden="true" />;
  return <img src={url} alt={alt} loading="lazy" decoding="async" className={classes()} {...rest} />;
}
