import { useEffect, useState, useSyncExternalStore } from 'react';

function subscribeOnline(callback: () => void): () => void {
  window.addEventListener('online', callback);
  window.addEventListener('offline', callback);
  return () => {
    window.removeEventListener('online', callback);
    window.removeEventListener('offline', callback);
  };
}

/** The browser's own idea of the network: false means certainly offline. */
export function useOnline(): boolean {
  return useSyncExternalStore(
    subscribeOnline,
    () => navigator.onLine,
    () => true,
  );
}

/** The current time, ticking every `intervalMs` (for live ages and elapsed times). */
export function useNow(intervalMs = 30_000): Date {
  const [now, setNow] = useState(() => new Date());
  useEffect(() => {
    const id = window.setInterval(() => setNow(new Date()), intervalMs);
    return () => window.clearInterval(id);
  }, [intervalMs]);
  return now;
}

/** Whether the window is at most `width` pixels wide. */
export function useNarrow(width = 760): boolean {
  const query = `(max-width: ${width}px)`;
  return useSyncExternalStore(
    (callback) => {
      const list = window.matchMedia?.(query);
      list?.addEventListener('change', callback);
      return () => list?.removeEventListener('change', callback);
    },
    () => window.matchMedia?.(query).matches ?? false,
    () => false,
  );
}
