/** Messages and card items as the hub sends them, for the chat's tests. */

import type { CardItem, ChatMessage } from '../../api/chat';

export function message(seq: number, overrides: Partial<ChatMessage> = {}): ChatMessage {
  return {
    id: `m_${seq}`,
    seq,
    role: 'assistant',
    kind: 'text',
    text: `text ${seq}`,
    files: [],
    transcript: null,
    created_at: '2026-12-07T09:00:00Z',
    turn: null,
    device: null,
    reply_to: null,
    mark: null,
    items: [],
    choice: null,
    ...overrides,
  };
}

export const item = (number: number, read: CardItem['read'], status: CardItem['status'] = 'pending'): CardItem => ({
  number,
  rev: `${number}`.padStart(16, 'a'),
  summary: `Action ${number}`,
  read,
  status,
  note: null,
});
