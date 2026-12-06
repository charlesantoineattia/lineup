/**
 * The page of a feature not built yet: its title and "Bientôt.", with the id of the item a
 * link asked for. A feature replaces it in its own folder (`features/<name>/routes.tsx`).
 */

import { useParams } from 'react-router';
import { Icon, type IconName } from '../design/Icon';
import { shellCopy } from './copy';

export function FeaturePlaceholder({ title, icon }: { title: string; icon: IconName }) {
  const params = useParams();
  const id = params.id ?? params.guideId ?? params.day;
  return (
    <section className="placeholder" aria-labelledby="placeholder-title">
      <h1 className="placeholder__title t-large-title" id="placeholder-title">
        <Icon name={icon} size={24} />
        {title}
      </h1>
      <p className="t-secondary">{shellCopy.placeholder.soon}</p>
      {id ? <p className="t-secondary t-mono">{shellCopy.placeholder.item(id)}</p> : null}
    </section>
  );
}
