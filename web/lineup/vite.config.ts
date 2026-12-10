/// <reference types="vitest/config" />
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import react from '@vitejs/plugin-react';
import type { AtRule, Plugin as CssPlugin, Rule } from 'postcss';
import { defineConfig, type Plugin } from 'vite';

const BASE = '/lineup/';
const here = (path: string) => fileURLToPath(new URL(path, import.meta.url));
const pkg = JSON.parse(readFileSync(here('./package.json'), 'utf8')) as { version: string };

/**
 * Emits `sw.js` from `sw/sw.js`, with the list of the build's files to precache and a
 * version derived from them: every deploy that changes a file changes the worker's bytes,
 * so the browser installs the new one.
 */
function serviceWorker(): Plugin {
  return {
    name: 'lineup-service-worker',
    apply: 'build',
    generateBundle(_options, bundle) {
      const files = Object.keys(bundle)
        .filter((name) => !name.endsWith('.map'))
        .sort();
      const shell = ['./', 'manifest.webmanifest', 'icons/icon-192.png', 'icons/favicon-32.png', ...files];
      const version = createHash('sha256').update(files.join('\n')).digest('hex').slice(0, 12);
      const source = readFileSync(here('./sw/sw.js'), 'utf8')
        .replace('__LINEUP_VERSION__', version)
        .replace('__LINEUP_PRECACHE__', JSON.stringify(shell));
      this.emitFile({ type: 'asset', fileName: 'sw.js', source });
    },
  };
}

/**
 * Puts every `:hover` rule of the app's CSS under `@media (hover: hover) and (pointer: fine)`,
 * so a tap on a phone never leaves a control looking hovered (U7 of the 2026-12 audit). The
 * stylesheets keep writing `:hover` plainly; a rule that also lists other selectors keeps them
 * where they were.
 */
function hoverWithAPointer(): CssPlugin {
  const query = '(hover: hover) and (pointer: fine)';
  const gated = (rule: Rule) => {
    type Container = { type: string; params?: string; parent?: unknown };
    for (let parent = rule.parent as Container | undefined; parent; parent = parent.parent as Container | undefined) {
      if (parent.type === 'atrule' && parent.params?.includes('hover: hover')) return true;
    }
    return false;
  };
  return {
    postcssPlugin: 'lineup-hover-with-a-pointer',
    Once(root, { postcss }) {
      const rules: Rule[] = [];
      root.walkRules((rule) => {
        const parent = rule.parent;
        if (parent?.type === 'atrule' && (parent as AtRule).name.endsWith('keyframes')) return;
        if (rule.selector.includes(':hover') && !gated(rule)) rules.push(rule);
      });
      for (const rule of rules) {
        const media = postcss.atRule({ name: 'media', params: query });
        const hover = rule.selectors.filter((selector) => selector.includes(':hover'));
        const others = rule.selectors.filter((selector) => !selector.includes(':hover'));
        if (others.length === 0) {
          rule.replaceWith(media);
          media.append(rule);
        } else {
          media.append(rule.clone({ selectors: hover }));
          rule.selectors = others;
          rule.after(media);
        }
      }
    },
  };
}

export default defineConfig({
  base: BASE,
  plugins: [react(), serviceWorker()],
  css: {
    postcss: { plugins: [hoverWithAPointer()] },
  },
  define: {
    __APP_VERSION__: JSON.stringify(pkg.version),
  },
  build: {
    outDir: 'dist',
    assetsDir: 'assets',
    sourcemap: false,
    // Everything in files: an inline data URL would need `img-src data:` for scripts too.
    assetsInlineLimit: 0,
  },
  server: {
    port: 5173,
    strictPort: true,
    proxy: {
      '/hub/v1': {
        target: process.env.LINEUP_HUB_URL ?? 'http://127.0.0.1:8000',
        changeOrigin: true,
        secure: true,
      },
    },
  },
  preview: {
    port: 4173,
    strictPort: true,
  },
  test: {
    environment: 'jsdom',
    globals: true,
    setupFiles: ['./src/test/setup.ts'],
    css: false,
    restoreMocks: true,
    // The longest screen tests type and click a lot: on a loaded runner they outlast the default 5 s.
    testTimeout: 20_000,
    // The fixtures' times read as in Paris, whatever the machine running the tests.
    env: { TZ: 'Europe/Paris' },
  },
});
