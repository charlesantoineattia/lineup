/**
 * What the assistant's card says under each of its screens, read from the pages those screens
 * already load (docs/hub-api.md §16 to §22), and whether something there waits for the user:
 * a portrait to read, last night's thoughts not answered yet, a follow-up to decide, a new
 * device on the network. A page not read (its feature off, a failure) leaves its row without
 * a line. The same rules as the native app's `AssistantDigest`.
 */

import type { Autonomy } from '../../api/autonomy';
import type { Dreams } from '../../api/dreams';
import type { FollowUp } from '../../api/followups';
import type { Portrait } from '../../api/portrait';
import type { NetworkDevice, SentinelOverview } from '../../api/sentinel';
import { chatCopy } from './copy';

export type AssistantScreen = 'portrait' | 'dreams' | 'followUps' | 'sentinel' | 'approvals';

export const ASSISTANT_SCREENS: AssistantScreen[] = ['portrait', 'dreams', 'followUps', 'sentinel', 'approvals'];

export interface CardLine {
  text: string;
  waits: boolean;
}

export interface CardPages {
  portrait?: Portrait | undefined;
  dreams?: Dreams | undefined;
  followUps?: FollowUp[] | undefined;
  sentinel?: SentinelOverview | undefined;
  devices?: NetworkDevice[] | undefined;
  autonomy?: Autonomy | undefined;
}

const line = (text: string, waits = false): CardLine => ({ text, waits });

export function cardLine(screen: AssistantScreen, pages: CardPages): CardLine | null {
  const copy = chatCopy.profile;
  switch (screen) {
    case 'portrait': {
      const page = pages.portrait;
      if (!page) return null;
      const waiting = page.portrait?.waiting;
      if (waiting) return line(copy.portraitWaiting(waiting.sections.reduce((n, s) => n + s.items.length, 0)), true);
      const facts = page.memory?.facts.length ?? 0;
      return line(facts > 0 ? copy.portraitFacts(facts) : copy.portraitNone);
    }
    case 'dreams': {
      if (!pages.dreams) return null;
      const night = pages.dreams.last_night;
      if (!night) return line(copy.dreamsNone);
      const dreamt = night.text !== null || night.proposal !== null;
      const waits = (dreamt && !night.answer) || (night.idea !== null && !night.idea.answer) || night.facts.some((fact) => !fact.answer);
      return line(dreamt ? copy.dreamsDream : night.idea ? copy.dreamsIdea : copy.dreamsFacts(night.facts.length), waits);
    }
    case 'followUps': {
      const followUps = pages.followUps;
      if (!followUps) return null;
      const asked = followUps.filter((f) => f.status === 'asked').length;
      if (asked > 0) return line(copy.followUpsAsked(asked), true);
      const open = followUps.filter((f) => f.status === 'waiting_send' || f.status === 'waiting_reply').length;
      return line(open > 0 ? copy.followUpsOpen(open) : copy.followUpsNone);
    }
    case 'sentinel': {
      const fresh = pages.devices?.filter((d) => d.status === 'new').length ?? 0;
      if (fresh > 0) return line(copy.sentinelNew(fresh), true);
      if (!pages.sentinel) return null;
      const on = pages.sentinel.rules.filter((r) => r.enabled && r.available).length;
      return line(on > 0 ? copy.sentinelRules(on) : copy.sentinelNone);
    }
    case 'approvals': {
      const autonomy = pages.autonomy;
      if (!autonomy) return null;
      if (!autonomy.settings.enabled) return line(copy.approvalsOff);
      const grants = autonomy.grants.length;
      return line(grants > 0 ? copy.approvalsGrants(grants) : copy.approvalsNone);
    }
  }
}

export function cardWaits(pages: CardPages): boolean {
  return ASSISTANT_SCREENS.some((screen) => cardLine(screen, pages)?.waits === true);
}
