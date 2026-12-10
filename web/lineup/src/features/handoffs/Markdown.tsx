/**
 * A note's markdown drawn as React elements, never as HTML: headings, paragraphs, lists,
 * quotes, code blocks, inline code, bold, italic and links. Nothing from the server is
 * evaluated (ARCHITECTURE §7). Links are live only when `links` says so (a note a trusted
 * computer signed), and then only `https:` and `http:` ones; otherwise their text shows,
 * not clickable, with the address in its tooltip.
 */

import { Fragment, createContext, useContext, type MouseEvent, type ReactNode } from 'react';

/**
 * Who decides about a link before it opens (the chat's link check): the address it points
 * to (null keeps it plain text) and what a click does. Without one, links open as they are.
 */
export interface LinkGuard {
  href: (url: string) => string | null;
  click: (url: string, text: string, event: MouseEvent<HTMLAnchorElement>) => void;
}

export const LinkGuardContext = createContext<LinkGuard | null>(null);

type Block =
  | { kind: 'heading'; level: number; text: string }
  | { kind: 'paragraph'; text: string }
  | { kind: 'list'; ordered: boolean; items: string[] }
  | { kind: 'quote'; text: string }
  | { kind: 'code'; text: string };

export function parseBlocks(source: string): Block[] {
  const blocks: Block[] = [];
  const lines = source.replace(/\r\n?/g, '\n').split('\n');
  let i = 0;
  while (i < lines.length) {
    const line = lines[i]!;
    const trimmed = line.trim();
    if (!trimmed) {
      i += 1;
      continue;
    }
    const fence = /^(```|~~~)/.exec(trimmed);
    if (fence) {
      const code: string[] = [];
      i += 1;
      while (i < lines.length && !lines[i]!.trim().startsWith(fence[1]!)) {
        code.push(lines[i]!);
        i += 1;
      }
      i += 1;
      blocks.push({ kind: 'code', text: code.join('\n') });
      continue;
    }
    const heading = /^(#{1,6})\s+(.*)$/.exec(trimmed);
    if (heading) {
      blocks.push({ kind: 'heading', level: heading[1]!.length, text: heading[2]!.replace(/\s+#+$/, '') });
      i += 1;
      continue;
    }
    const bullet = /^([-*+]|\d+[.)])\s+/;
    if (bullet.test(trimmed)) {
      const ordered = /^\d/.test(trimmed);
      const items: string[] = [];
      while (i < lines.length && lines[i]!.trim()) {
        const current = lines[i]!.trim();
        if (bullet.test(current)) items.push(current.replace(bullet, ''));
        else if (items.length > 0) items[items.length - 1] += ` ${current}`;
        i += 1;
      }
      blocks.push({ kind: 'list', ordered, items });
      continue;
    }
    if (trimmed.startsWith('>')) {
      const quote: string[] = [];
      while (i < lines.length && lines[i]!.trim().startsWith('>')) {
        quote.push(lines[i]!.trim().replace(/^>\s?/, ''));
        i += 1;
      }
      blocks.push({ kind: 'quote', text: quote.join(' ') });
      continue;
    }
    const paragraph: string[] = [];
    while (i < lines.length) {
      const current = lines[i]!.trim();
      if (!current || /^(#{1,6}\s|```|~~~|>|[-*+]\s|\d+[.)]\s)/.test(current)) break;
      paragraph.push(current);
      i += 1;
    }
    blocks.push({ kind: 'paragraph', text: paragraph.join('\n') });
  }
  return blocks;
}

// Code, bold, italic (not inside a word: `snake_case` stays text), [text](url), a bare URL.
const INLINE =
  /(`[^`]+`)|(\*\*[^*]+\*\*|(?<!\w)__[^_]+__(?!\w))|((?<![\w*])\*[^*\s][^*]*\*(?![\w*])|(?<!\w)_[^_\s][^_]*_(?!\w))|(\[[^\]]+\]\([^)\s]+\))|(https?:\/\/[^\s<>()]+[^\s<>().,;:!?'"])/g;

function safeHref(url: string): string | null {
  try {
    const parsed = new URL(url);
    return parsed.protocol === 'https:' || parsed.protocol === 'http:' ? parsed.href : null;
  } catch {
    return null;
  }
}

function Link({ text, url, links }: { text: string; url: string; links: boolean }) {
  const guard = useContext(LinkGuardContext);
  const href = links ? (guard ? guard.href(url) : safeHref(url)) : null;
  if (href && guard) {
    return (
      <a
        className="md-link"
        href={href}
        target={href.startsWith('/') ? undefined : '_blank'}
        rel="noopener noreferrer nofollow"
        onClick={(event) => guard.click(url, text === url ? '' : text, event)}
      >
        {text}
      </a>
    );
  }
  if (!href) {
    return (
      <span className="md-link md-link--off" title={url}>
        {text}
      </span>
    );
  }
  return (
    <a className="md-link" href={href} target="_blank" rel="noopener noreferrer nofollow">
      {text}
    </a>
  );
}

export function inline(text: string, links: boolean, key = ''): ReactNode[] {
  const nodes: ReactNode[] = [];
  let last = 0;
  let index = 0;
  for (const match of text.matchAll(INLINE)) {
    const start = match.index ?? 0;
    if (start > last) nodes.push(text.slice(last, start));
    const [whole, code, strong, em, link, bare] = match;
    const k = `${key}-${index++}`;
    if (code) nodes.push(<code key={k}>{code.slice(1, -1)}</code>);
    else if (strong) nodes.push(<strong key={k}>{inline(strong.slice(2, -2), links, k)}</strong>);
    else if (em) nodes.push(<em key={k}>{inline(em.slice(1, -1), links, k)}</em>);
    else if (link) {
      const parts = /^\[([^\]]+)\]\(([^)\s]+)\)$/.exec(link)!;
      nodes.push(<Link key={k} text={parts[1]!} url={parts[2]!} links={links} />);
    } else if (bare) nodes.push(<Link key={k} text={bare} url={bare} links={links} />);
    else nodes.push(whole);
    last = start + whole.length;
  }
  if (last < text.length) nodes.push(text.slice(last));
  return nodes;
}

/** The words of a line of markdown without its marks: what `inline` draws, as plain text. */
function plainInline(text: string): string {
  return text.replace(INLINE, (whole: string, code?: string, strong?: string, em?: string, link?: string) => {
    if (code) return code.slice(1, -1);
    if (strong) return plainInline(strong.slice(2, -2));
    if (em) return plainInline(em.slice(1, -1));
    if (link) return /^\[([^\]]+)\]/.exec(link)?.[1] ?? link;
    return whole;
  });
}

/** Markdown as the plain text a reader sees (a reply's quote; #173, R6): no `**`, `#` or `[]()`. */
export function plainText(source: string): string {
  return parseBlocks(source)
    .map((block) => {
      if (block.kind === 'code') return block.text;
      if (block.kind === 'list') return block.items.map(plainInline).join(' ');
      return plainInline(block.text);
    })
    .join(' ');
}

function lines(text: string, links: boolean): ReactNode {
  return text.split('\n').map((line, index) => (
    <Fragment key={index}>
      {index > 0 ? <br /> : null}
      {inline(line, links, String(index))}
    </Fragment>
  ));
}

export function Markdown({ source, links, lang }: { source: string; links: boolean; lang?: string }) {
  return (
    <div className="markdown" lang={lang} data-hub-content>
      {parseBlocks(source).map((block, index) => {
        switch (block.kind) {
          case 'heading': {
            const Tag = block.level <= 2 ? 'h3' : 'h4';
            return (
              <Tag key={index} className={`markdown__heading markdown__heading--${Math.min(block.level, 4)}`}>
                {inline(block.text, links)}
              </Tag>
            );
          }
          case 'paragraph':
            return <p key={index}>{lines(block.text, links)}</p>;
          case 'list': {
            const Tag = block.ordered ? 'ol' : 'ul';
            return (
              <Tag key={index} className="markdown__list">
                {block.items.map((item, i) => (
                  <li key={i}>{inline(item, links, String(i))}</li>
                ))}
              </Tag>
            );
          }
          case 'quote':
            return <blockquote key={index}>{inline(block.text, links)}</blockquote>;
          case 'code':
            return (
              <pre key={index}>
                <code>{block.text}</code>
              </pre>
            );
        }
      })}
    </div>
  );
}
