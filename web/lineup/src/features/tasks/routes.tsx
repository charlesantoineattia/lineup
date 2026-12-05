import type { RouteObject } from 'react-router';
import { PAGES } from '../../app/links';
import { TasksScreen } from './TasksScreen';

/** `/tasks`: the assistant's tasks, in the toolbar's scope. */
export const tasksRoutes: RouteObject[] = [{ path: PAGES.tasks, element: <TasksScreen /> }];
