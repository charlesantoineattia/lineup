/** An image of the hub (guide image, meal photo), loaded with the token; a quiet well meanwhile. */

import type { ImgHTMLAttributes } from 'react';
import { useHubImage } from '../api/images';

export function HubImage({
  path,
  alt,
  className,
  ...rest
}: { path: string | null; alt: string } & Omit<ImgHTMLAttributes<HTMLImageElement>, 'src' | 'alt'>) {
  const { url } = useHubImage(path);
  if (!path) return null;
  if (!url) return <span className={['hub-image hub-image--loading', className].filter(Boolean).join(' ')} aria-hidden="true" />;
  return <img src={url} alt={alt} className={['hub-image', className].filter(Boolean).join(' ')} {...rest} />;
}
