/**
 * The assistant's tasks and the three writes on them (the native `TasksStore`): "Passer aujourd’hui"
 * and the space move are sent at once; "Annuler la tâche" waits 5 s behind "Annuler".
 */

import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useCallback, useMemo, useState } from 'react';
import type { HubResponse } from '../../api/client';
import { isHubError } from '../../api/errors';
import { hub } from '../../api/hub';
import { cancelTask, moveTask, skipTask, tasksQuery, type AssistantTask, type TasksResponse } from '../../api/tasks';
import type { Space } from '../../api/types';
import { useSession } from '../../auth/session';
import { commonCopy, errorMessage } from '../../shared/copy';
import { useOnline } from '../../shared/hooks';
import { notesErrorMessage } from '../../shared/notesErrors';
import { useStaging } from '../../shared/staging';
import { useToast } from '../../shared/toast';
import { dayKey } from '../reminders/remindersModel';
import { tasksCopy as copy } from './copy';
import { applyTaskWrite, type TaskWrite } from './tasksModel';

type Cached = HubResponse<TasksResponse>;

export function useTasks() {
  const { session } = useSession();
  const queryClient = useQueryClient();
  const toast = useToast();
  const online = useOnline();
  const query = useQuery({ ...tasksQuery(hub), enabled: session !== null });
  const staging = useStaging<TaskWrite>();
  const { staged } = staging;
  /** Cancelled from this screen: their row says "annulée", not "terminée". */
  const [canceled, setCanceled] = useState<ReadonlySet<string>>(new Set());

  const data = query.data?.data;
  const tasks = useMemo(() => {
    const now = new Date();
    const today = dayKey(now);
    return (data?.tasks ?? []).map((task) => {
      const write = staged.get(task.id);
      return write ? applyTaskWrite(task, write, now, today) : task;
    });
  }, [data, staged]);

  const readOnly = !online || (query.data?.offline ?? false) || isHubError(query.error, 'upstream');

  const put = useCallback(
    (next: AssistantTask) => {
      queryClient.setQueryData<Cached>(['tasks'], (old) =>
        old ? { ...old, data: { ...old.data, tasks: old.data.tasks.map((task) => (task.id === next.id ? next : task)) } } : old,
      );
      void queryClient.invalidateQueries({ queryKey: ['overview'] });
    },
    [queryClient],
  );

  const send = useCallback(
    async (task: AssistantTask, write: TaskWrite): Promise<boolean> => {
      try {
        const answer =
          write.kind === 'skip'
            ? await skipTask(hub, task.id)
            : write.kind === 'cancel'
              ? await cancelTask(hub, task.id)
              : await moveTask(hub, task.id, write.space);
        put(answer.task);
        staging.release(task.id);
        return true;
      } catch (error) {
        staging.release(task.id);
        if (!isHubError(error)) throw error;
        if (error.code === 'not_found' || error.code === 'changed_elsewhere') void query.refetch();
        if (error.code === 'changed_elsewhere') {
          toast.show({ text: errorMessage(error) });
          return false;
        }
        toast.show({
          text: `${commonCopy.state.sendFailed} · ${notesErrorMessage(error, query.dataUpdatedAt)}`,
          action:
            error.code === 'not_found' || error.code === 'invalid'
              ? undefined
              : {
                  label: commonCopy.retry,
                  onClick: () => {
                    staging.hold(task.id, write);
                    void send(task, write);
                  },
                },
        });
        return false;
      }
    },
    [put, staging, toast, query],
  );

  const immediate = useCallback(
    async (task: AssistantTask, write: TaskWrite, text: string) => {
      staging.hold(task.id, write);
      if (await send(task, write)) toast.show({ text });
    },
    [staging, send, toast],
  );

  const actions = useMemo(
    () => ({
      skip: (task: AssistantTask) => void immediate(task, { kind: 'skip' }, copy.toast.skipped),
      move: (task: AssistantTask, space: Space) =>
        void immediate(task, { kind: 'move', space }, copy.toast.moved(space === 'pro' ? commonCopy.space.pro : commonCopy.space.perso)),
      cancel: (task: AssistantTask) => {
        setCanceled((ids) => new Set(ids).add(task.id));
        staging.stage(task.id, { kind: 'cancel' }, () => void send(task, { kind: 'cancel' }));
        toast.show({ text: copy.toast.canceled, action: { label: copy.toast.undo, onClick: () => staging.undo(task.id) } });
      },
      undoLast: () => staging.undoLast(),
    }),
    [immediate, staging, send, toast],
  );

  return { query, data, tasks, readOnly, actions, staged, canceled };
}
