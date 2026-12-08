/**
 * What the app needs to use WhatsApp and the remote browser once the server runs them
 * (docs/hub-api.md §2.5): the QR code that links WhatsApp, and a one-time link to the
 * browser's page.
 */

import type { HubClient } from './client';

export interface WhatsAppLink {
  state: 'linked' | 'scan' | 'starting' | 'failed';
  qr: string | null;
  chat: boolean;
}

export function whatsappLink(client: HubClient): Promise<WhatsAppLink> {
  return client.request<WhatsAppLink>('/whatsapp/link');
}

export async function browserDoor(client: HubClient): Promise<string> {
  const answer = await client.request<{ link: string }>('/browser/door', { method: 'POST', body: {} });
  return answer.link;
}
