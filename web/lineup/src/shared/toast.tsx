/**
 * A capsule toast at the bottom of the window (DESIGN §4.4), 5 s. `action` gives it a
 * button ("Annuler" for an undo, "Réessayer" for a failed send).
 */

import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState, type ReactNode } from 'react';

export interface Toast {
  id: number;
  text: string;
  detail?: string;
  action?: { label: string; onClick: () => void };
  /** How long it stays; 5 s by default. */
  durationMs?: number;
}

interface ToastValue {
  show: (toast: Omit<Toast, 'id'>) => void;
  dismiss: () => void;
}

const ToastContext = createContext<ToastValue | null>(null);
const DURATION_MS = 5000;

export function ToastProvider({ children }: { children: ReactNode }) {
  const [toast, setToast] = useState<Toast | null>(null);
  const counter = useRef(0);
  const show = useCallback((next: Omit<Toast, 'id'>) => {
    counter.current += 1;
    setToast({ ...next, id: counter.current });
  }, []);
  const dismiss = useCallback(() => setToast(null), []);

  useEffect(() => {
    if (!toast) return;
    const timer = window.setTimeout(() => setToast((current) => (current?.id === toast.id ? null : current)), toast.durationMs ?? DURATION_MS);
    return () => window.clearTimeout(timer);
  }, [toast]);

  const value = useMemo(() => ({ show, dismiss }), [show, dismiss]);
  return (
    <ToastContext.Provider value={value}>
      {children}
      <div className="toast-region" role="status" aria-live="polite">
        {toast ? (
          <div className="toast" key={toast.id}>
            <span>
              {toast.text}
              {toast.detail ? <span className="toast__detail">{toast.detail}</span> : null}
            </span>
            {toast.action ? (
              <button
                type="button"
                className="button button--plain"
                onClick={() => {
                  toast.action?.onClick();
                  dismiss();
                }}
              >
                {toast.action.label}
              </button>
            ) : null}
          </div>
        ) : null}
      </div>
    </ToastContext.Provider>
  );
}

export function useToast(): ToastValue {
  const value = useContext(ToastContext);
  if (!value) throw new Error('useToast needs a ToastProvider.');
  return value;
}
