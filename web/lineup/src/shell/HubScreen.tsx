/**
 * The Pro and Perso hubs (the iPhone's `HubScreen`, DESIGN §6.1, §7.1): the root of a phone's
 * Pro and Perso tabs, a large title over an inset grouped list, each row a place of the space
 * with what it holds and what needs you. A page of its own at any width.
 */

import { useId } from 'react';
import { Link } from 'react-router';
import type { Space } from '../api/types';
import { Icon } from '../design/Icon';
import { useOverview } from '../shared/useOverview';
import { shellCopy } from './copy';
import { hubPlaces, type Place, type PlaceId } from './places';

export function HubScreen({ space }: { space: Space }) {
  const titleId = useId();
  const places = hubPlaces(space);
  const data = useOverview().data?.data;
  return (
    <section className={`hub hub--${space}`} aria-labelledby={titleId}>
      <h1 className={`t-large-title${space === 'perso' ? ' t-rounded' : ''}`} id={titleId}>
        {shellCopy.groups[space]}
      </h1>
      <ul className="hub__list">
        {places.map((place) => (
          <HubRow key={place.id} place={place} count={data && place.count ? place.count(data, place.space ?? 'all') : 0} />
        ))}
      </ul>
    </section>
  );
}

function HubRow({ place, count }: { place: Place; count: number }) {
  const about = (shellCopy.about as Partial<Record<PlaceId, string>>)[place.id];
  return (
    <li>
      <Link to={place.to} className="hub-row">
        <span className="hub-row__tile" style={{ color: place.color }} aria-hidden="true">
          <Icon name={place.icon} size={17} />
        </span>
        <span className="hub-row__text">
          <span className="hub-row__title">{place.title}</span>
          {about ? <span className="hub-row__about">{about}</span> : null}
        </span>
        {count > 0 ? <span className="hub-row__count">{count}</span> : null}
        <Icon name="chevronRight" size={13} className="hub-row__chevron" />
      </Link>
    </li>
  );
}
