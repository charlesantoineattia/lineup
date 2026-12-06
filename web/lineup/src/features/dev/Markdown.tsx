/**
 * A PR description as markdown, rendered safely: React elements only (no HTML string is ever
 * parsed, so raw HTML reads as text), links only to `https:`, `http:` and `mailto:` and always
 * in a new tab with `rel="noopener noreferrer"`. Headings, paragraphs, lists, quotes, fenced
 * and inline code, bold, italic, links and bare URLs; anything else stays plain text.
 */

import type { ReactNode } from 'react';

type Block =
  | { kind: 'heading'; level: number; text: string }
  | { kind: 'paragraph'; text: string }
  | { kind: 'list'; ordered: boolean; items: string[] }
  | { kind: 'quote'; text: string }
  | { kind: 'code'; text: string };

const LIST_ITEM = /^\s{0,3}(?:([-*+])|(\d{1,9})[.)])\s+(.*)$/;

export function parseBlocks(source: string): Block[] {
  const lines = source.replace(/\r\n?/g, '\n').split('\n');
  const blocks: Block[] = [];
  let index = 0;
  while (index < lines.length) {
    const line = lines[index]!;
    if (line.trim() === '') {
      index += 1;
      continue;
    }
    const fence = /^\s{0,3}(`{3,}|~{3,})/.exec(line);
    if (fence) {
      const marker = fence[1]!;
      const body: string[] = [];
      index += 1;
      while (index < lines.length && !lines[index]!.trim().startsWith(marker)) {
        body.push(lines[index]!);
        index += 1;
      }
      index += 1;
      blocks.push({ kind: 'code', text: body.join('\n') });
      continue;
    }
    const heading = /^\s{0,3}(#{1,6})\s+(.*?)\s*#*\s*$/.exec(line);
    if (heading) {
      blocks.push({ kind: 'heading', level: heading[1]!.length, text: heading[2]! });
      index += 1;
      continue;
    }
    if (/^\s{0,3}>/.test(line)) {
      const body: string[] = [];
      while (index < lines.length && /^\s{0,3}>/.test(lines[index]!)) {
        body.push(lines[index]!.replace(/^\s{0,3}>\s?/, ''));
        index += 1;
      }
      blocks.push({ kind: 'quote', text: body.join('\n') });
      continue;
    }
    const item = LIST_ITEM.exec(line);
    if (item) {
      const ordered = item[2] !== undefined;
      const items: string[] = [];
      while (index < lines.length) {
        const current = LIST_ITEM.exec(lines[index]!);
        if (current && (current[2] !== undefined) === ordered) {
          items.push(current[3]!);
        } else if (lines[index]!.trim() !== '' && /^\s{2,}/.test(lines[index]!) && items.length > 0) {
          items[items.length - 1] += ` ${lines[index]!.trim()}`;
        } else {
          break;
        }
        index += 1;
      }
      blocks.push({ kind: 'list', ordered, items });
      continue;
    }
    const body: string[] = [];
    while (
      index < lines.length &&
      lines[index]!.trim() !== '' &&
      !/^\s{0,3}(#{1,6}\s|>|`{3,}|~{3,})/.test(lines[index]!) &&
      !LIST_ITEM.test(lines[index]!)
    ) {
      body.push(lines[index]!);
      index += 1;
    }
    blocks.push({ kind: 'paragraph', text: body.join('\n') });
  }
  return blocks;
}

/** The link's address when it may be followed, else null (`javascript:`, `data:`, relative…). */
export function safeHref(raw: string): string | null {
  const href = raw.trim();
  if (!/^(https?:\/\/|mailto:)/i.test(href)) return null;
  try {
    const url = new URL(href);
    return ['https:', 'http:', 'mailto:'].includes(url.protocol) ? url.href : null;
  } catch {
    return null;
  }
}

const INLINE = /(`+)([^`]|[^`][\s\S]*?[^`])\1(?!`)|\*\*([^*]+?)\*\*|__([^_]+?)__|\*([^*\s][^*]*?)\*|(?<![\w])_([^_\s][^_]*?)_(?![\w])|\[([^\]]+)\]\(\s*([^)\s]+)(?:\s+"[^"]*")?\s*\)|(https?:\/\/[^\s<>()]+[^\s<>().,;:!?'"])/;

function link(href: string, children: ReactNode, key: number): ReactNode {
  const safe = safeHref(href);
  if (!safe) return <span key={key}>{children}</span>;
  return (
    <a key={key} href={safe} target="_blank" rel="noopener noreferrer" className="dev-md__link">
      {children}
    </a>
  );
}

export function renderInline(text: string, depth = 0): ReactNode[] {
  const out: ReactNode[] = [];
  let rest = text;
  let key = 0;
  while (rest.length > 0) {
    const match = depth > 3 ? null : INLINE.exec(rest);
    if (!match) {
      out.push(rest);
      break;
    }
    if (match.index > 0) out.push(rest.slice(0, match.index));
    const [whole, , code, strong, strongAlt, em, emAlt, label, href, bare] = match;
    if (code !== undefined) {
      out.push(
        <code key={key} className="dev-md__code">
          {code.trim()}
        </code>,
      );
    } else if (strong !== undefined || strongAlt !== undefined) {
      out.push(<strong key={key}>{renderInline(strong ?? strongAlt ?? '', depth + 1)}</strong>);
    } else if (em !== undefined || emAlt !== undefined) {
      out.push(<em key={key}>{renderInline(em ?? emAlt ?? '', depth + 1)}</em>);
    } else if (label !== undefined && href !== undefined) {
      out.push(link(href, renderInline(label, depth + 1), key));
    } else if (bare !== undefined) {
      out.push(link(bare, bare, key));
    }
    key += 1;
    rest = rest.slice(match.index + whole.length);
  }
  return out;
}

function withBreaks(text: string): ReactNode[] {
  return text.split('\n').flatMap((line, index) => (index === 0 ? renderInline(line) : [<br key={`br${index}`} />, ...renderInline(line)]));
}

export function Markdown({ source }: { source: string }) {
  return (
    <div className="dev-md" lang="en">
      {parseBlocks(source).map((block, index) => {
        switch (block.kind) {
          case 'heading':
            return (
              <p key={index} className={`dev-md__heading dev-md__heading--${Math.min(block.level, 3)}`}>
                {renderInline(block.text)}
              </p>
            );
          case 'paragraph':
            return <p key={index}>{withBreaks(block.text)}</p>;
          case 'quote':
            return <blockquote key={index}>{withBreaks(block.text)}</blockquote>;
          case 'code':
            return (
              <pre key={index} className="dev-md__pre">
                <code>{block.text}</code>
              </pre>
            );
          case 'list': {
            const items = block.items.map((item, i) => <li key={i}>{renderInline(item)}</li>);
            return block.ordered ? <ol key={index}>{items}</ol> : <ul key={index}>{items}</ul>;
          }
        }
      })}
    </div>
  );
}
