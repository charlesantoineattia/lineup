import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
// The design CSS first: a feature's own rules refine it instead of losing to it, rule for
// rule, at equal specificity (#173, U49).
import './design/tokens.css';
import './design/base.css';
import './design/components.css';
import './design/dialog.css';
import { App } from './app/App';

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <App />
  </StrictMode>,
);

// The service worker exists in the build only (vite.config.ts emits it); its scope is the
// app's own path, so it never sees the rest of the hub's origin.
if (import.meta.env.PROD && 'serviceWorker' in navigator) {
  window.addEventListener('load', () => {
    void navigator.serviceWorker.register(`${import.meta.env.BASE_URL}sw.js`, { scope: import.meta.env.BASE_URL });
  });
}
