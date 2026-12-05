import { useQuery } from '@tanstack/react-query';
import { Fragment, type ReactNode } from 'react';
import { getAbout } from '../api/about';
import { isHubError } from '../api/errors';
import { hub } from '../api/hub';
import { useSession } from '../auth/session';
import { aboutStore, readAbout } from './assistant';

/**
 * Asks the server who it is once signed in, and draws the app again when the name or the
 * features changed (copy reads them at render time). A server without `/about` keeps the
 * defaults.
 */
export function AboutProvider({ children }: { children: ReactNode }) {
  const { session } = useSession();
  const about = aboutStore.use();
  useQuery({
    queryKey: ['about'],
    enabled: session !== null,
    staleTime: 60 * 60 * 1000,
    queryFn: async () => {
      try {
        const answer = readAbout(await getAbout(hub));
        if (answer) aboutStore.set(answer);
        return answer;
      } catch (error) {
        if (isHubError(error, 'not_found')) return null;
        throw error;
      }
    },
  });
  const key = `${about.assistant_name}|${about.features?.join(',') ?? '*'}`;
  return <Fragment key={key}>{children}</Fragment>;
}
