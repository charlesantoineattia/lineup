// The Copy buttons of the site's code blocks: the cloud config and the install command on
// the landing page (get.js), every block of the docs (docs.js). A button copies its block's
// text exactly as shown: no space added or trimmed, the last newline kept. The Clipboard API
// first; where it is missing (a page not served over HTTPS, an old browser) or refuses, a
// hidden text area selected and copied with execCommand. The button reads "Copied ✓" for two
// seconds and a live region says it. Text and nodes only, never markup: the CSP allows
// scripts from this site and nothing inline.

export const SHOWN_MS = 2000;

/** A block's text as the reader sees it, line endings made \n. */
export function blockText(element) {
  return element.textContent.replace(/\r\n?/g, '\n');
}

/** True once the text is on the clipboard. */
export async function copyText(text, { clipboard = globalThis.navigator?.clipboard, doc = globalThis.document } = {}) {
  if (typeof clipboard?.writeText === 'function') {
    try {
      await clipboard.writeText(text);
      return true;
    } catch {
      // Refused (no focus, a permission, a browser without it over plain HTTP): the old way.
    }
  }
  return copyBySelection(text, doc);
}

/** The old way: select all of a hidden, read-only text area holding the text, and copy. */
export function copyBySelection(text, doc) {
  if (!doc?.body || typeof doc.execCommand !== 'function') return false;
  const area = doc.createElement('textarea');
  area.value = text;
  area.readOnly = true; // no keyboard popping up on a phone
  area.tabIndex = -1;
  area.className = 'copy-buffer';
  area.setAttribute('aria-hidden', 'true');
  const back = doc.activeElement;
  doc.body.append(area);
  area.select();
  area.setSelectionRange(0, text.length); // iOS selects nothing on select() alone
  let copied = false;
  try {
    copied = doc.execCommand('copy') === true;
  } catch {
    copied = false;
  }
  area.remove();
  back?.focus?.({ preventScroll: true });
  return copied;
}

/** Selects a block on the page, for the reader to copy by hand when copying failed. */
export function selectBlock(element) {
  const doc = element.ownerDocument;
  const selection = doc.defaultView?.getSelection?.();
  if (!selection) return;
  const range = doc.createRange();
  range.selectNodeContents(element);
  selection.removeAllRanges();
  selection.addRange(range);
}

function announce(status, message) {
  if (!status || !message) return;
  // Emptied first, so the same words said twice in a row are said again.
  status.textContent = '';
  setTimeout(() => {
    status.textContent = message;
  }, 50);
}

/**
 * Wires a Copy button to a block and shows it (it stays hidden without this script).
 * Its words come from its data attributes: data-done ("Copied"), data-said (what the live
 * region says) and data-failed. `before`, if given, runs first: it may return other words
 * for the live region, or a promise of them when it has to wait.
 */
export function wireCopy(button, { block, status, before }) {
  const label = button.textContent;
  let timer = 0;
  button.hidden = false;
  button.addEventListener('click', async () => {
    const prepared = before ? before() : undefined;
    // Awaited only when it must be: Safari lets a page write to the clipboard only while
    // the click is being handled, and an await can end that.
    const said = prepared instanceof Promise ? await prepared : prepared;
    const copied = await copyText(blockText(block));
    clearTimeout(timer);
    if (!copied) {
      button.textContent = label;
      selectBlock(block);
      announce(status, button.dataset.failed);
      return;
    }
    const tick = button.ownerDocument.createElement('span');
    tick.className = 'tick';
    tick.setAttribute('aria-hidden', 'true');
    tick.textContent = ' ✓';
    button.replaceChildren(button.dataset.done || label, tick);
    announce(status, said || button.dataset.said);
    timer = setTimeout(() => {
      button.textContent = label;
    }, SHOWN_MS);
  });
}

/** A Copy button under every block of a page (the docs), with the words of `status`. */
export function addCopyButtons(doc, blocks, status) {
  const words = status?.dataset ?? {};
  for (const pre of blocks) {
    const row = doc.createElement('p');
    row.className = 'copy-row';
    const button = doc.createElement('button');
    button.type = 'button';
    button.className = 'button secondary small';
    button.textContent = words.copy || 'Copy';
    button.dataset.done = words.done || 'Copied';
    button.dataset.said = words.said || 'Copied to the clipboard.';
    button.dataset.failed = words.failed || 'Could not copy: the text is selected, copy it by hand.';
    row.append(button);
    pre.after(row);
    wireCopy(button, { block: pre.querySelector('code') ?? pre, status });
  }
}
