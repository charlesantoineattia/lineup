/** What Lieux computes: the drafts its two forms edit, the lines its rows say, its failures in words. */

import { isHubError } from '../../api/errors';
import {
  RADIUS,
  isEnabled,
  placeIds,
  zoneSource,
  type LocationZone,
  type PlaceForm,
  type ZoneKind,
  type ZoneTask,
  type ZoneTaskForm,
} from '../../api/location';
import type { IconName } from '../../design/Icon';
import { commonCopy, errorMessage } from '../../shared/copy';
import { number } from '../../shared/format';
import { listOf } from '../../shared/i18n';
import { placesCopy as copy } from './copy';

const NBSP = ' ';

/** A failed call in words; `off` for a `404` (the hub's location off, or no tasks folder). */
export function placesErrorText(error: unknown, off: string): string {
  if (!isHubError(error)) return commonCopy.error.unknown;
  const raw = error.body?.code;
  if (raw === 'name_taken' || error.code === 'name_taken') return copy.error.nameTaken;
  if (raw === 'too_many') return copy.error.tooMany;
  if (raw === 'read_only') return copy.error.readOnly;
  if (raw === 'storage') return copy.error.storage;
  if (error.code === 'disabled') return copy.error.disabled;
  if (error.code === 'not_found') return off;
  if (error.code === 'invalid') return copy.error.invalid;
  return errorMessage(error);
}

/** The menu's durations, with the hub's own when it is none of them. */
export function keptChoices(current: number): number[] {
  return [...new Set([0, 1, 3, 7, 14, 30, 90, 180, 365, current])].sort((a, b) => a - b);
}

/** The lost-phone menu's hours (0: never), with the hub's own when it is none of them. */
export function lostPhoneChoices(current: number): number[] {
  return [...new Set([0, 3, 6, 12, 24, 48, current])].sort((a, b) => a - b);
}

const EARTH_RADIUS_M = 6_371_000;

function metresBetween(lat1: number, lon1: number, lat2: number, lon2: number): number {
  const rad = Math.PI / 180;
  const dLat = (lat2 - lat1) * rad;
  const dLon = (lon2 - lon1) * rad;
  const a = Math.sin(dLat / 2) ** 2 + Math.cos(lat1 * rad) * Math.cos(lat2 * rad) * Math.sin(dLon / 2) ** 2;
  return 2 * EARTH_RADIUS_M * Math.asin(Math.sqrt(a));
}

/** The place a point lies in, the nearest centre when places overlap; null outside them all. */
export function zoneAt(zones: LocationZone[], latitude: number, longitude: number): LocationZone | null {
  let best: { zone: LocationZone; metres: number } | null = null;
  for (const zone of zones) {
    const metres = metresBetween(latitude, longitude, zone.latitude, zone.longitude);
    if (metres <= zone.radius_m && (!best || metres < best.metres)) best = { zone, metres };
  }
  return best?.zone ?? null;
}

/** "850 m", "2,4 km", "36 km". */
export function distanceText(metres: number): string {
  if (metres < 1000) return `${number(Math.round(metres / 10) * 10)}${NBSP}m`;
  return `${number(metres / 1000, metres < 10_000 ? 1 : 0)}${NBSP}km`;
}

export function zoneIcon(zone: LocationZone): IconName {
  const source = zoneSource(zone);
  return source === 'home' ? 'house' : source === 'spot' ? 'wind' : 'pin';
}

export function originText(zone: LocationZone): string {
  return copy.origin[zoneSource(zone)](Math.round(zone.radius_m));
}

export function whenText(kind: ZoneKind, places: string[]): string {
  const place = listOf(places, 'disjunction');
  return kind === 'exit' ? copy.whenExit(place) : copy.whenEnter(place);
}

/** The tasks waiting for none of the places that exist now. */
export function lostTasks(tasks: ZoneTask[], zones: LocationZone[]): ZoneTask[] {
  const ids = new Set(zones.map((zone) => zone.id));
  return tasks.filter((task) => !placeIds(task).some((id) => ids.has(id)));
}

/** A place being added or changed; the coordinates as typed. */
export interface PlaceDraft {
  zoneId: string | null;
  name: string;
  latitude: string;
  longitude: string;
  radius: number;
}

export function placeDraftOf(zone: LocationZone): PlaceDraft {
  return {
    zoneId: zone.id,
    name: zone.name,
    latitude: String(zone.latitude),
    longitude: String(zone.longitude),
    radius: zone.radius_m,
  };
}

/** A new place starts where the first one is (home), else in Paris. */
export function newPlaceDraft(near: LocationZone | undefined): PlaceDraft {
  return {
    zoneId: null,
    name: '',
    latitude: String(near?.latitude ?? 48.8566),
    longitude: String(near?.longitude ?? 2.3522),
    radius: RADIUS.initial,
  };
}

function coordinate(text: string, limit: number): number | null {
  const trimmed = text.trim().replace(',', '.');
  if (trimmed === '') return null;
  const value = Number(trimmed);
  return Number.isFinite(value) && Math.abs(value) <= limit ? value : null;
}

/** The form to send, or null while a field is missing or out of range. */
export function placeForm(draft: PlaceDraft): PlaceForm | null {
  const name = draft.name.trim();
  const latitude = coordinate(draft.latitude, 90);
  const longitude = coordinate(draft.longitude, 180);
  if (!name || latitude === null || longitude === null) return null;
  return { name, latitude, longitude, radius_m: draft.radius };
}

/** A zone task being added or changed. `until` is kept as it was: the form does not show it. */
export interface TaskDraft {
  taskId: string | null;
  rev: string | null;
  zones: string[];
  kind: ZoneKind;
  title: string;
  request: string;
  until: string | null;
  enabled: boolean;
}

export function taskDraftOf(task: ZoneTask): TaskDraft {
  return {
    taskId: task.id,
    rev: task.rev,
    zones: placeIds(task),
    kind: task.kind,
    title: task.title,
    request: task.request,
    until: task.until,
    enabled: isEnabled(task),
  };
}

export function newTaskDraft(zone: string): TaskDraft {
  return { taskId: null, rev: null, zones: [zone], kind: 'enter', title: '', request: '', until: null, enabled: true };
}

/** The form to send, its places in the order of the list, or null while it is incomplete. */
export function taskForm(draft: TaskDraft, zones: LocationZone[]): ZoneTaskForm | null {
  const ordered = zones.map((zone) => zone.id).filter((id) => draft.zones.includes(id));
  const title = draft.title.trim();
  const request = draft.request.trim();
  if (ordered.length === 0 || !title || !request) return null;
  return { zones: ordered, kind: draft.kind, title, request, until: draft.until, enabled: draft.enabled };
}
