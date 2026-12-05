/** Assistant tasks (docs/hub-api.md §6.3): read-mostly, written by asking the assistant. */

import { queryOptions } from '@tanstack/react-query';
import type { HubClient, HubResponse } from './client';
import type { AssistantTask } from './overview';
import type { Sources, Space } from './types';

export type { AssistantTask } from './overview';

export interface TasksResponse {
  tasks: AssistantTask[];
  sources: Sources;
}

const taskPath = (id: string) => `/tasks/${encodeURIComponent(id)}`;

export function listTasks(client: HubClient): Promise<HubResponse<TasksResponse>> {
  return client.send<TasksResponse>('/tasks', { query: { include: 'past' } });
}

export function tasksQuery(client: HubClient) {
  return queryOptions({
    queryKey: ['tasks'] as const,
    queryFn: () => listTasks(client),
    staleTime: 30_000,
    refetchInterval: 60_000,
  });
}

/** Repeating tasks only (`422` on a one-off): done for today. */
export function skipTask(client: HubClient, id: string) {
  return client.request<{ task: AssistantTask }>(`${taskPath(id)}/skip`, { method: 'POST' });
}

export function cancelTask(client: HubClient, id: string) {
  return client.request<{ task: AssistantTask }>(`${taskPath(id)}/cancel`, { method: 'POST' });
}

export function moveTask(client: HubClient, id: string, space: Space) {
  return client.request<{ task: AssistantTask }>(`${taskPath(id)}/space`, { method: 'PUT', body: { space } });
}
