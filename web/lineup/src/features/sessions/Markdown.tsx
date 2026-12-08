/**
 * The markdown of a transcript, drawn as React elements (never as HTML): paragraphs, headings,
 * lists, quotes, fenced code in a monospaced block with horizontal scroll and a copy button,
 * inline code, bold and italic. Links stay plain text: session text is written by people and
 * models, so nothing in it is followed (API §8). Redacted secrets read "secret masqué", and
 * the words find looks for are marked.
 */

import { Fragment, type ReactNode } from 'react';
import { sessionsCopy } from './copy';
import { Glyph } from './Glyph';
import { SECRET_MARK, fold } from './model';

type Block =
  | { kind: 'paragraph'; text: string }
  | { kind: 'heading'; level: number; text: string }
  | { kind: 'code'; lang: string; text: string }
  | { kind: 'list'; ordered: boolean; start: number; items: string[] }
  | { kind: 'quote'; text: string }
  | { kind: 'rule' };

const FENCE = /^\s{0,3}(```+|~~~+)\s*([\w+#.-]*)\s*$/;
const HEADING = /^\s{0,3}(#{1,6})\s+(.*)$/;
const BULLET = /^\s{0,3}[-*+]\s+(.*)$/;
const ORDERED = /^\s{0,3}(\d{1,9})[.)]\s+(.*)$/;
const QUOTE = /^\s{0,3}>\s?(.*)$/;
const RULE = /^\s{0,3}([-*_])(\s*\1){2,}\s*$/;

export function parseBlocks(source: string): Block[] {
  const lines = source.replace(/\r\n?/g, '\n').split('\n');
  const blocks: Block[] = [];
  let paragraph: string[] = [];
  const flush = () => {
    if (paragraph.length > 0) blocks.push({ kind: 'paragraph', text: paragraph.join('\n') });
    paragraph = [];
  };
  for (let i = 0; i < lines.length; i += 1) {
    const line = lines[i]!;
    const fence = FENCE.exec(line);
    if (fence) {
      flush();
      const marker = fence[1]!;
      const body: string[] = [];
      i += 1;
      while (i < lines.length && !lines[i]!.trim().startsWith(marker)) {
        body.push(lines[i]!);
        i += 1;
      }
      blocks.push({ kind: 'code', lang: fence[2] ?? '', text: body.join('\n') });
      continue;
    }
    if (line.trim() === '') {
      flush();
      continue;
    }
    const heading = HEADING.exec(line);
    if (heading) {
      flush();
      blocks.push({ kind: 'heading', level: heading[1]!.length, text: heading[2]! });
      continue;
    }
    if (RULE.test(line)) {
      flush();
      blocks.push({ kind: 'rule' });
      continue;
    }
    const bullet = BULLET.exec(line);
    const ordered = ORDERED.exec(line);
    if (bullet || ordered) {
      flush();
      const isOrdered = !bullet;
      const items: string[] = [];
      const start = ordered ? Number(ordered[1]) : 1;
      while (i < lines.length) {
        const current = lines[i]!;
        const match = isOrdered ? ORDERED.exec(current) : BULLET.exec(current);
        if (match) {
          items.push((isOrdered ? match[2] : match[1]) ?? '');
        } else if (current.trim() !== '' && /^\s{2,}/.test(current) && items.length > 0) {
          items[items.length - 1] += `\n${current.trim()}`;
        } else {
          break;
        }
        i += 1;
      }
      i -= 1;
      blocks.push({ kind: 'list', ordered: isOrdered, start, items });
      continue;
    }
    const quote = QUOTE.exec(line);
    if (quote) {
      flush();
      const body: string[] = [];
      while (i < lines.length) {
        const match = QUOTE.exec(lines[i]!);
        if (!match) break;
        body.push(match[1] ?? '');
        i += 1;
      }
      i -= 1;
      blocks.push({ kind: 'quote', text: body.join('\n') });
      continue;
    }
    paragraph.push(line);
  }
  flush();
  return blocks;
}

// --- Inline --------------------------------------------------------------------------------

type Inline = { kind: 'text' | 'code' | 'strong' | 'em'; text: string };

const INLINE = /(`+)([\s\S]*?[^`])\1(?!`)|\*\*(?=\S)([\s\S]*?\S)\*\*|(?<![\w*])\*(?=\S)([^*\n]*?\S)\*(?![\w*])|(?<![\w_])_(?=\S)([^_\n]*?\S)_(?![\w_])|!?\[([^\]\n]+)\]\(([^)\s]+)\)/g;

export function parseInline(text: string): Inline[] {
  const parts: Inline[] = [];
  let last = 0;
  for (const match of text.matchAll(INLINE)) {
    const at = match.index ?? 0;
    if (at > last) parts.push({ kind: 'text', text: text.slice(last, at) });
    if (match[2] !== undefined) parts.push({ kind: 'code', text: match[2].trim() === '' ? match[2] : match[2].replace(/^ (.*) $/, '$1') });
    else if (match[3] !== undefined) parts.push({ kind: 'strong', text: match[3] });
    else if (match[4] !== undefined) parts.push({ kind: 'em', text: match[4] });
    else if (match[5] !== undefined) parts.push({ kind: 'em', text: match[5] });
    else if (match[6] !== undefined) parts.push({ kind: 'text', text: `${match[6]} (${match[7]})` });
    last = at + match[0].length;
  }
  if (last < text.length) parts.push({ kind: 'text', text: text.slice(last) });
  return parts;
}

/** Ranges of `text` where the folded `needle` is found, in the original text's positions. */
export function findRanges(text: string, needle: string): [number, number][] {
  if (!needle) return [];
  let folded = '';
  const origin: number[] = [];
  let i = 0;
  for (const char of text) {
    const piece = fold(char);
    for (let k = 0; k < piece.length; k += 1) origin.push(i);
    folded += piece;
    i += char.length;
  }
  origin.push(text.length);
  const ranges: [number, number][] = [];
  let from = 0;
  for (;;) {
    const at = folded.indexOf(needle, from);
    if (at === -1) break;
    ranges.push([origin[at]!, origin[at + needle.length] ?? text.length]);
    from = at + needle.length;
  }
  return ranges;
}

/** Plain text with its secret marks and find hits. */
export function MarkedText({ text, needle }: { text: string; needle?: string }) {
  const pieces = text.split(SECRET_MARK);
  return (
    <>
      {pieces.map((piece, index) => (
        <Fragment key={index}>
          {index > 0 ? <span className="secret-mark">{sessionsCopy.transcript.secret}</span> : null}
          <Highlighted text={piece} needle={needle} />
        </Fragment>
      ))}
    </>
  );
}

function Highlighted({ text, needle }: { text: string; needle?: string }) {
  const ranges = needle ? findRanges(text, needle) : [];
  if (ranges.length === 0) return <>{text}</>;
  const out: ReactNode[] = [];
  let last = 0;
  ranges.forEach(([start, end], index) => {
    if (start > last) out.push(text.slice(last, start));
    out.push(
      <mark key={index} className="find-mark">
        {text.slice(start, end)}
      </mark>,
    );
    last = end;
  });
  if (last < text.length) out.push(text.slice(last));
  return <>{out}</>;
}

function InlineText({ text, needle }: { text: string; needle?: string }) {
  return (
    <>
      {parseInline(text).map((part, index) => {
        const content = <MarkedText text={part.text} needle={needle} />;
        switch (part.kind) {
          case 'code':
            return (
              <code key={index} className="inline-code">
                {content}
              </code>
            );
          case 'strong':
            return <strong key={index}>{content}</strong>;
          case 'em':
            return <em key={index}>{content}</em>;
          default:
            return <Fragment key={index}>{content}</Fragment>;
        }
      })}
    </>
  );
}

function Lines({ text, needle }: { text: string; needle?: string }) {
  const lines = text.split('\n');
  return (
    <>
      {lines.map((line, index) => (
        <Fragment key={index}>
          {index > 0 ? <br /> : null}
          <InlineText text={line} needle={needle} />
        </Fragment>
      ))}
    </>
  );
}

export function CodeBlock({
  text,
  lang,
  needle,
  onCopy,
}: {
  text: string;
  lang?: string;
  needle?: string;
  onCopy: (text: string) => void;
}) {
  return (
    <div className="code-block">
      <div className="code-block__bar">
        <span className="code-block__lang t-mono">{lang}</span>
        <button
          type="button"
          className="button button--icon code-block__copy"
          onClick={() => onCopy(text.split(SECRET_MARK).join(sessionsCopy.transcript.secret))}
          aria-label={sessionsCopy.action.copyCode}
          title={sessionsCopy.action.copyCode}
        >
          <Glyph name="copy" size={14} />
        </button>
      </div>
      <pre className="code-block__pre" tabIndex={0}>
        <code>
          <MarkedText text={text} needle={needle} />
        </code>
      </pre>
    </div>
  );
}

export function Markdown({ text, needle, onCopy }: { text: string; needle?: string; onCopy: (text: string) => void }) {
  return (
    <div className="markdown" data-hub-content>
      {parseBlocks(text).map((block, index) => {
        switch (block.kind) {
          case 'paragraph':
            return (
              <p key={index}>
                <Lines text={block.text} needle={needle} />
              </p>
            );
          case 'heading':
            return (
              <p key={index} className={`markdown__heading markdown__heading--${Math.min(block.level, 3)}`}>
                <InlineText text={block.text} needle={needle} />
              </p>
            );
          case 'code':
            return <CodeBlock key={index} text={block.text} lang={block.lang} needle={needle} onCopy={onCopy} />;
          case 'list': {
            const items = block.items.map((item, k) => (
              <li key={k}>
                <Lines text={item} needle={needle} />
              </li>
            ));
            return block.ordered ? (
              <ol key={index} start={block.start}>
                {items}
              </ol>
            ) : (
              <ul key={index}>{items}</ul>
            );
          }
          case 'quote':
            return (
              <blockquote key={index}>
                <Lines text={block.text} needle={needle} />
              </blockquote>
            );
          case 'rule':
            return <hr key={index} />;
        }
      })}
    </div>
  );
}
