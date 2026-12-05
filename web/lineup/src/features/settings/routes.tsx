import type { RouteObject } from 'react-router';
import { PAGES } from '../../app/links';
import { ApprovalsScreen } from './ApprovalsScreen';
import { FollowUpsScreen } from './FollowUpsScreen';
import { SentinelScreen } from './SentinelScreen';
import { SettingsScreen } from './SettingsScreen';

export const settingsRoutes: RouteObject[] = [
  { path: PAGES.settings, element: <SettingsScreen /> },
  { path: PAGES.followUps, element: <FollowUpsScreen /> },
  { path: PAGES.sentinel, element: <SentinelScreen /> },
  { path: PAGES.approvals, element: <ApprovalsScreen /> },
];
