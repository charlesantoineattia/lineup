/**
 * The Mails screen (docs/hub-api.md §25, `hub_mail_automations.py`): what the assistant does to
 * the user's emails by itself. The rules are standing approvals of mail writes; the sentences
 * (`rule`, `question`, `done`) come from the hub in the app's language (`?lang=`), with the
 * user's own folder, account and sender names inside: text only.
 */

import { queryOptions } from '@tanstack/react-query';
import { language } from '../shared/i18n';
import { newIdempotencyKey, type HubClient } from './client';

export interface MailRule {
  id: string;
  kind: 'file' | 'flag';
  tool: string;
  account: string;
  folder: string | null;
  to_account: string | null;
  sender: string | null;
  domain: string | null;
  rule: string;
  /** A sender's or domain's rule: each email is still proposed for one tap (absent before). */
  proposes?: boolean;
  enabled: boolean;
  source: 'vote' | 'message' | 'app';
  created_at: string | null;
  uses: number;
  last_used_at: string | null;
  last: { subject: string; from: string; at: string | null } | null;
}

export interface MailOffer {
  id: string;
  tool: string;
  pattern: Record<string, string>;
  sender: string;
  folder: string;
  account: string;
  to_account: string;
  question: string;
  rule: string;
  accepted: number;
}

export interface MailAction {
  id: string;
  rule_id: string | null;
  kind: 'file' | 'flag';
  account: string;
  folder: string | null;
  to_account: string | null;
  subject: string;
  from: string;
  done: string;
  at: string | null;
  undoable: boolean;
  undone_at: string | null;
}

export interface MailRules {
  /** False while the standing approvals' own switch is off: no rule applies. */
  applying: boolean;
  rules: MailRule[];
  offers: MailOffer[];
}

export interface MailActivity {
  days: number;
  activity: MailAction[];
}

export function mailRulesQuery(client: HubClient) {
  const lang = language();
  return queryOptions({
    queryKey: ['mail-automations', 'rules', lang] as const,
    queryFn: () => client.request<MailRules>('/mail/automations/rules', { query: { lang } }),
  });
}

export function mailActivityQuery(client: HubClient) {
  const lang = language();
  return queryOptions({
    queryKey: ['mail-automations', 'activity', lang] as const,
    queryFn: () => client.request<MailActivity>('/mail/automations/activity', { query: { lang } }),
  });
}

/** Paused, a rule is kept and applies to nothing until resumed. */
export function setMailRuleEnabled(client: HubClient, id: string, enabled: boolean) {
  return client.request<{ rule: MailRule }>(`/mail/automations/rules/${encodeURIComponent(id)}`, {
    method: 'PATCH',
    body: { enabled },
    query: { lang: language() },
  });
}

/** Taken back for good: the hub never offers it again. */
export function deleteMailRule(client: HubClient, id: string) {
  return client.request<void>(`/mail/automations/rules/${encodeURIComponent(id)}`, { method: 'DELETE' });
}

/** « Toujours » makes the sender's rule; « Non » means it is never offered again. */
export function answerMailOffer(client: HubClient, id: string, accept: boolean, key = newIdempotencyKey()) {
  return client.request<{ rule: MailRule | null }>(`/mail/automations/offers/${encodeURIComponent(id)}`, {
    method: 'POST',
    body: { accept },
    idempotencyKey: key,
    query: { lang: language() },
  });
}

/** The email filed goes back where it came from, the flag comes off; nothing is deleted. */
export function undoMailAction(client: HubClient, id: string) {
  return client.request<{ action: MailAction }>(`/mail/automations/activity/${encodeURIComponent(id)}/undo`, {
    method: 'POST',
    body: {},
    query: { lang: language() },
  });
}
