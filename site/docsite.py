"""The docs and the features page of lineup-agent.tech, written from the repository's Markdown
by site/build.py.

- docs/*.md, README.md (/docs/), CONTRIBUTING.md and SECURITY.md become /docs/<page>/:
  Markdown through markdown-it-py; the raw HTML a doc holds goes through an allow-list (a
  few tags, src/href/alt/width only, rewritten like every link), everything else dropped or
  shown as text, since pull requests from anyone change the docs; links between docs
  rewritten to the site's addresses, links to other files of the repository to GitHub;
  code coloured on the server by Pygments; a search index for assets/docs.js.
- docs/features.md and docs/features.fr.md (one line per feature, a fixed structure that
  parse_features checks) become /en/features/ and /fr/features/, and the README's overview
  between its two markers (python3 site/docsite.py readme writes it).

    python3 site/docsite.py readme [--check]
"""

from __future__ import annotations

import html
import json
import posixpath
import re
import sys
from dataclasses import dataclass, field
from html.parser import HTMLParser
from pathlib import Path

from markdown_it import MarkdownIt
from pygments import highlight
from pygments.formatters import HtmlFormatter
from pygments.lexers import get_lexer_by_name
from pygments.util import ClassNotFound

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
DOCS = ROOT / "docs"
README = ROOT / "README.md"
NAV = HERE / "src" / "docs-nav.json"
FEATURE_SOURCES = {"en": "docs/features.md", "fr": "docs/features.fr.md"}
README_START = "<!-- features:start -->"
README_END = "<!-- features:end -->"
# Files of docs/ copied next to the pages, for the docs' images and clips. No SVG: opened on
# its own it is a document of the site's origin.
ASSET_SUFFIXES = {".png", ".jpg", ".jpeg", ".gif", ".webp", ".mp4"}


class DocsError(ValueError):
    pass


# --- Markdown ---------------------------------------------------------------------------


def slugify(text: str) -> str:
    """The anchor GitHub gives a heading, so links written for GitHub land on the site too."""
    text = re.sub(r"[^\w\- ]", "", text.strip().lower())
    return text.replace(" ", "-")


ALLOWED_TAGS = {"a", "b", "br", "code", "details", "em", "i", "img", "kbd"}
ALLOWED_TAGS |= {"p", "strong", "sub", "summary", "sup"}
VOID_TAGS = {"br", "img"}
# Dropped with what they hold (in a block of HTML; inline, what they hold is shown as text).
DROPPED_TAGS = {"iframe", "math", "noscript", "object", "script", "style", "svg", "template"}
DROPPED_TAGS |= {"textarea", "title"}


class _Sanitizer(HTMLParser):
    """Raw HTML of a doc, re-written from an allow-list: comments, unknown tags and every
    attribute but a link's href and an image's src, alt and size are left out."""

    def __init__(self, links: Links, source: str) -> None:
        super().__init__(convert_charrefs=True)
        self.links, self.source = links, source
        self.out: list[str] = []
        self.open: list[str] = []
        self.skip = 0

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        if tag in DROPPED_TAGS:
            self.skip += 1
        elif not self.skip and tag in ALLOWED_TAGS:
            self.out.append(self._tag(tag, {k: v or "" for k, v in attrs}))
            if tag not in VOID_TAGS:
                self.open.append(tag)

    def handle_startendtag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        if not self.skip and tag in ALLOWED_TAGS and tag not in DROPPED_TAGS:
            self.out.append(self._tag(tag, {k: v or "" for k, v in attrs}))

    def handle_endtag(self, tag: str) -> None:
        if tag in DROPPED_TAGS:
            self.skip = max(0, self.skip - 1)
        elif not self.skip and tag in ALLOWED_TAGS and tag not in VOID_TAGS:
            self.out.append(f"</{tag}>")
            if tag in self.open:
                self.open.remove(tag)

    def handle_data(self, data: str) -> None:
        if not self.skip:
            self.out.append(html.escape(data, quote=False))

    def _tag(self, tag: str, attrs: dict[str, str]) -> str:
        if tag == "img":
            src = self.links.resolve(attrs.get("src", ""), self.source) or ""
            alt = html.escape(attrs.get("alt", ""))
            if src.startswith("https://"):
                return f'<a href="{html.escape(src)}">{alt or html.escape(src)}</a>'
            if not src.startswith("/"):
                return alt
            size = "".join(
                f' {name}="{attrs[name]}"'
                for name in ("width", "height")
                if attrs.get(name, "").isdigit()
            )
            return f'<img src="{html.escape(src)}" alt="{alt}"{size} loading="lazy">'
        if tag == "a":
            href = self.links.resolve(attrs.get("href", ""), self.source)
            return f'<a href="{html.escape(href)}">' if href else "<a>"
        if tag == "p" and attrs.get("align", "").lower() == "center":
            return '<p class="center">'
        return f"<{tag}>"


def sanitize(raw: str, links: Links, source: str, block: bool) -> str:
    parser = _Sanitizer(links, source)
    parser.feed(raw)
    parser.close()
    closing = "".join(f"</{tag}>" for tag in reversed(parser.open)) if block else ""
    return "".join(parser.out) + closing


def _raw_html(block: bool):
    def rule(self, tokens, idx, options, env) -> str:
        return sanitize(tokens[idx].content, env["links"], env["source"], block)

    return rule


def _highlight(code: str, lang: str, _attrs: str) -> str:
    if not lang:
        return ""
    try:
        lexer = get_lexer_by_name(lang.split()[0].lower())
    except ClassNotFound:
        return ""
    return highlight(code, lexer, HtmlFormatter(nowrap=True, classprefix="hl-"))


def _image(self, tokens, idx, options, env) -> str:
    token = tokens[idx]
    src = token.attrGet("src") or ""
    alt = self.renderInlineAsText(token.children or [], options, env)
    if src.startswith("/"):
        return f'<img src="{html.escape(src)}" alt="{html.escape(alt)}" loading="lazy">'
    if src.startswith("https://"):
        return f'<a href="{html.escape(src)}">{html.escape(alt or src)}</a>'
    return html.escape(alt)


def _heading_close(self, tokens, idx, options, env) -> str:
    anchor = tokens[idx - 2].attrGet("id")
    link = f'<a class="anchor" href="#{html.escape(anchor)}" aria-hidden="true" tabindex="-1">#</a>'
    return f"{link}</{tokens[idx].tag}>\n"


def markdown() -> MarkdownIt:
    md = MarkdownIt("commonmark", {"html": True, "linkify": False, "typographer": False}).enable(
        ["table", "strikethrough"]
    )
    md.options["highlight"] = _highlight
    md.add_render_rule("html_block", _raw_html(block=True))
    md.add_render_rule("html_inline", _raw_html(block=False))
    md.add_render_rule("image", _image)
    md.add_render_rule("heading_close", _heading_close)
    md.add_render_rule("table_open", lambda *_: '<div class="table"><table>\n')
    md.add_render_rule("table_close", lambda *_: "</table></div>\n")
    return md


@dataclass
class Links:
    """Where a link of the repository's Markdown leads on the site."""

    repo_url: str
    routes: dict[str, str]

    def resolve(self, href: str, source: str) -> str | None:
        href = href.strip()
        if href.startswith("#"):
            return href
        if re.match(r"^(https?:|mailto:)", href, re.I):
            return href
        if re.match(r"^[a-z][a-z0-9+.-]*:", href, re.I) or href.startswith("//"):
            return None
        path, _, fragment = href.partition("#")
        fragment = f"#{fragment}" if fragment else ""
        if not path:
            return fragment or None
        target = posixpath.normpath(posixpath.join(posixpath.dirname(source), path))
        if target.startswith(".."):
            return None
        if target in self.routes:
            return self.routes[target] + fragment
        for lang, features in FEATURE_SOURCES.items():
            if target == features:
                return f"/{lang}/features/{fragment}"
        if target.startswith("docs/") and Path(target).suffix.lower() in ASSET_SUFFIXES:
            return f"/{target}"
        return f"{self.repo_url}/blob/main/{target}{fragment}"


def plain(children) -> str:
    words = []
    for child in children or []:
        if child.type in ("text", "code_inline"):
            words.append(child.content)
        elif child.type in ("softbreak", "hardbreak"):
            words.append(" ")
    return "".join(words)


@dataclass
class Section:
    heading: str
    anchor: str
    level: int
    text: list[str] = field(default_factory=list)


@dataclass
class Rendered:
    title: str
    html: str
    toc: list[Section]
    sections: list[Section]
    links: list[tuple[str, str]]


def render_markdown(md: MarkdownIt, text: str, source: str, links: Links) -> Rendered:
    tokens = md.parse(text)
    seen: dict[str, int] = {}
    title = ""
    sections = [Section("", "", 1)]
    found: list[tuple[str, str]] = []
    for i, token in enumerate(tokens):
        if token.type == "heading_open":
            words = plain(tokens[i + 1].children)
            anchor = slugify(words)
            if anchor in seen:
                seen[anchor] += 1
                anchor = f"{anchor}-{seen[anchor]}"
            else:
                seen[anchor] = 0
            token.attrSet("id", anchor)
            level = int(token.tag[1])
            if level == 1 and not title:
                title = words
            elif level in (2, 3):
                sections.append(Section(words, anchor, level))
            continue
        if token.type == "inline":
            for child in token.children or []:
                for name in ("href", "src"):
                    value = child.attrGet(name)
                    if value is None:
                        continue
                    found.append((value, source))
                    resolved = links.resolve(value, source)
                    if resolved is None:
                        child.attrs.pop(name, None)
                    else:
                        child.attrSet(name, resolved)
            if tokens[i - 1].type != "heading_open":
                sections[-1].text.append(plain(token.children))
        elif token.type in ("fence", "code_block"):
            sections[-1].text.append(token.content)
    body = md.renderer.render(tokens, md.options, {"links": links, "source": source})
    return Rendered(title, body, [s for s in sections if s.level in (2, 3)], sections, found)


def inline_html(md: MarkdownIt, text: str, source: str, links: Links) -> str:
    tokens = md.parseInline(text)
    for token in tokens:
        for child in token.children or []:
            href = child.attrGet("href")
            if href is not None:
                resolved = links.resolve(href, source)
                if resolved is None:
                    child.attrs.pop("href", None)
                else:
                    child.attrSet("href", resolved)
    return md.renderer.render(tokens, md.options, {"links": links, "source": source})


# --- Features -----------------------------------------------------------------------------

WORDS = {
    "en": {"built_in": "Built in", "optional": "Optional", "soon": "Coming soon"},
    "fr": {"built_in": "Intégré", "optional": "En option", "soon": "Bientôt"},
}
_ITEM = re.compile(
    r"^- \*\*(?P<name>[^*]+)\*\*\s?: (?P<text>.+?) _(?P<tag>[^_:()]+?)"
    r"(?: \((?P<note>[^)]+)\))?(?:\s?: (?P<needs>[^_]+?))?\._"
    r"(?: \[(?P<more>[^\]]+)\]\((?P<href>[^)\s]+)\))?"
    r"(?: <!-- (?P<keys>[^>]*?) -->)?$"
)
_KEYS = re.compile(r"^(tools|hub): ([a-z0-9_]+(?:, [a-z0-9_]+)*)$")
_CATEGORY = re.compile(
    r"^<!-- category: (?P<slug>[a-z][a-z0-9-]{0,30})(?:; alt: (?P<alt>[^<>]+))? -->$"
)
MEDIA = DOCS / "images" / "features"
IMAGE_SUFFIXES = (".webp", ".png", ".jpg", ".gif")


@dataclass
class Feature:
    name: str
    text: str
    kind: str
    note: str
    needs: str
    more: str
    href: str
    tools: tuple[str, ...]
    hub: tuple[str, ...]

    @property
    def built_in(self) -> bool:
        return self.kind == "built_in"


@dataclass
class Category:
    """A category; its anchor is the stable slug of its comment line, the same in every
    language, and names its optional picture or clip, docs/images/features/<anchor>.*"""

    title: str
    anchor: str
    summary: str
    features: list[Feature]
    alt: str = ""


@dataclass
class FeaturePage:
    lang: str
    title: str
    intro: str
    categories: list[Category]

    @property
    def features(self) -> list[Feature]:
        return [f for c in self.categories for f in c.features]


def _keys(raw: str | None, where: str) -> dict[str, tuple[str, ...]]:
    keys: dict[str, tuple[str, ...]] = {"tools": (), "hub": ()}
    for part in (raw or "").split(";"):
        part = part.strip()
        if not part:
            continue
        match = _KEYS.match(part)
        if not match:
            raise DocsError(f"{where}: keys are 'tools: a, b; hub: c', not {part!r}")
        keys[match.group(1)] = tuple(match.group(2).split(", "))
    return keys


def parse_features(text: str, lang: str) -> FeaturePage:
    """docs/features.md's fixed structure: a title, an intro, then for each category a
    heading, one summary paragraph and one line per feature."""
    words = WORDS[lang]
    lines = text.splitlines()
    if not lines or not lines[0].startswith("# "):
        raise DocsError("line 1: the page starts with '# <title>'")
    title, intro, categories = lines[0][2:].strip(), [], []
    paragraph: list[str] = []
    for number, line in enumerate(lines[1:], start=2):
        where = f"line {number}"
        if line.startswith("## "):
            name = line[3:].strip()
            categories.append(Category(name, "", "", []))
            paragraph = []
        elif categories and line.startswith("<!-- category:"):
            match = _CATEGORY.match(line)
            if not match or categories[-1].anchor or categories[-1].summary:
                raise DocsError(
                    f"{where}: right under the heading, '<!-- category: <slug> -->' "
                    "(optionally '; alt: <the picture in words>')"
                )
            categories[-1].anchor = match.group("slug")
            categories[-1].alt = (match.group("alt") or "").strip()
        elif not categories:
            intro.append(line)
        elif line.startswith("- "):
            match = _ITEM.match(line)
            if not match:
                raise DocsError(
                    f"{where}: a feature is '- **Name**: what it does. _{words['built_in']}._ "
                    f"or _{words['optional']}: what it needs._ [link](page.md)'"
                )
            tag = match.group("tag").strip()
            kinds = {word: kind for kind, word in words.items()}
            if tag not in kinds:
                raise DocsError(f"{where}: {tag!r} is not one of {', '.join(words.values())}")
            kind = kinds[tag]
            if (kind == "optional") != bool(match.group("needs")):
                raise DocsError(f"{where}: an optional feature says what it needs, and only it")
            keys = _keys(match.group("keys"), where)
            categories[-1].features.append(
                Feature(
                    name=match.group("name").strip(),
                    text=match.group("text").strip(),
                    kind=kind,
                    note=match.group("note") or "",
                    needs=(match.group("needs") or "").strip(),
                    more=match.group("more") or "",
                    href=match.group("href") or "",
                    tools=keys["tools"],
                    hub=keys["hub"],
                )
            )
        elif line.strip():
            if categories[-1].features:
                raise DocsError(f"{where}: after the features of a category, only features")
            paragraph.append(line.strip())
            categories[-1].summary = " ".join(paragraph)
    for category in categories:
        if not category.anchor:
            raise DocsError(f"{category.title}: no '<!-- category: <slug> -->' line")
        if not category.summary or not category.features:
            raise DocsError(f"{category.title}: a summary paragraph and at least one feature")
    slugs = [category.anchor for category in categories]
    if len(slugs) != len(set(slugs)):
        raise DocsError("two categories have the same slug")
    if not categories:
        raise DocsError("no category ('## <name>')")
    return FeaturePage(lang, title, "\n".join(intro).strip(), categories)


def load_features(lang: str) -> FeaturePage:
    return parse_features((ROOT / FEATURE_SOURCES[lang]).read_text(), lang)


def category_media(category: Category, media: Path | None = None) -> dict[str, str]:
    """The category's picture or clip in docs/images/features/, by its slug: a clip
    (<slug>.mp4, with <slug>.webp as its poster when there is one), else a picture. Empty
    when there is none: the pages then show nothing for it."""
    media = media or MEDIA
    found: dict[str, str] = {}
    for suffix in IMAGE_SUFFIXES:
        if (media / f"{category.anchor}{suffix}").is_file():
            found["image"] = f"images/features/{category.anchor}{suffix}"
            break
    if (media / f"{category.anchor}.mp4").is_file():
        found["video"] = f"images/features/{category.anchor}.mp4"
    return found


def media_html(category: Category, media: Path | None = None) -> str:
    found = category_media(category, media)
    alt = html.escape(category.alt or category.title)
    if "video" in found:
        poster = f' poster="/docs/{found["image"]}"' if "image" in found else ""
        return (
            f'<video class="media" src="/docs/{found["video"]}"{poster} muted loop playsinline'
            f' preload="none" aria-label="{alt}" data-play-when-seen></video>'
        )
    if "image" in found:
        return f'<img class="media" src="/docs/{found["image"]}" alt="{alt}" loading="lazy">'
    return ""


def readme_overview(page: FeaturePage, site_url: str, media: Path | None = None) -> str:
    rows = []
    for c in page.categories:
        row = f"- **{c.title}** ({len(c.features)}): {c.summary}"
        image = category_media(c, media).get("image")
        if image:
            alt = html.escape(c.alt or c.title)
            row += f'<br><img src="docs/{image}" width="420" alt="{alt}">'
        rows.append(row)
    total = len(page.features)
    return "\n".join(
        [
            README_START,
            f"{total} features in {len(page.categories)} categories, each in a line here:",
            "",
            *rows,
            "",
            f"**[All {total} features, one line each](docs/features.md)**, also on "
            f"[{site_url.removeprefix('https://')}]({site_url}/en/features/).",
            README_END,
        ]
    )


def readme_with_overview(readme: str, overview: str) -> str:
    start, end = readme.find(README_START), readme.find(README_END)
    if start < 0 or end < start:
        raise DocsError(f"README.md has no {README_START} … {README_END} block")
    return readme[:start] + overview + readme[end + len(README_END) :]


def features_html(md: MarkdownIt, page: FeaturePage, links: Links, text: dict[str, str]) -> str:
    source = FEATURE_SOURCES[page.lang]
    total = len(page.features)
    built_in = sum(f.built_in for f in page.features)
    count = (
        text["features_count"]
        .replace("{features}", str(total))
        .replace("{categories}", str(len(page.categories)))
        .replace("{built_in}", str(built_in))
    )
    chips = "".join(
        f'<li><a href="#{html.escape(c.anchor)}">{html.escape(c.title)}'
        f"<span>{len(c.features)}</span></a></li>"
        for c in page.categories
    )
    intro = render_markdown(md, page.intro, source, links).html
    jump = html.escape(text["features_jump"])
    out = [
        '<section class="features-hero" aria-labelledby="features-title">',
        f'<h1 id="features-title">{html.escape(page.title)}</h1>',
        f'<div class="lead">{intro}</div>',
        f'<p class="stats">{html.escape(count)}</p>',
        f'<nav class="chips" aria-label="{jump}"><ul>{chips}</ul></nav>',
        "</section>",
    ]
    for category in page.categories:
        anchor = html.escape(category.anchor)
        out.append(f'<section class="feature-group" id="{anchor}" aria-labelledby="{anchor}-t">')
        out.append(f'<header><h2 id="{anchor}-t">{html.escape(category.title)}</h2>')
        summary = inline_html(md, category.summary, source, links)
        out.append(f"<p>{summary}</p></header>")
        out.append(media_html(category))
        out.append('<ul class="feature-list">')
        for feature in category.features:
            badge = WORDS[page.lang][feature.kind]
            css = feature.kind.replace("_", "-")
            out.append("<li>")
            out.append(
                f'<div class="feature-head"><h3>{html.escape(feature.name)}</h3>'
                f'<span class="badge {css}">{html.escape(badge)}</span></div>'
            )
            sentence = feature.text[:1].upper() + feature.text[1:]
            out.append(f"<p>{inline_html(md, sentence, source, links)}</p>")
            detail = feature.needs or feature.note
            if detail:
                label = text["features_needs"] if feature.needs else text["features_note"]
                out.append(
                    f'<p class="needs"><span>{html.escape(label)}</span> '
                    f"{inline_html(md, detail, source, links)}</p>"
                )
            if feature.href:
                target = links.resolve(feature.href, source)
                if target:
                    out.append(
                        f'<a class="more" href="{html.escape(target)}">'
                        f"{html.escape(feature.more)}</a>"
                    )
            out.append("</li>")
        out.append("</ul></section>")
    return "\n".join(out)


def categories_html(page: FeaturePage) -> str:
    """The landing page's list of categories, each leading to its part of the features page."""
    items = []
    for category in page.categories:
        href = f"/{page.lang}/features/#{category.anchor}"
        items.append(
            f'<li><a href="{html.escape(href)}"><strong>{html.escape(category.title)}</strong>'
            f"<span>{len(category.features)}</span></a>"
            f"<p>{html.escape(category.summary)}</p></li>"
        )
    return '<ul class="categories">' + "".join(items) + "</ul>"


# --- Docs ---------------------------------------------------------------------------------


@dataclass
class Doc:
    name: str
    source: str
    url: str
    label: str
    topic: str
    rendered: Rendered

    @property
    def title(self) -> str:
        """The page's heading; the README's is the project's name, so it is the overview."""
        if self.name == "README":
            return self.label
        return self.rendered.title or self.label


def nav_topics() -> list[dict]:
    return json.loads(NAV.read_text())["topics"]


COMMUNITY = ("CONTRIBUTING.md", "SECURITY.md")
DOC_NAME = re.compile(r"[a-z0-9-]+")


def doc_sources() -> dict[str, str]:
    """Every page the docs show, by name: README.md as the overview, docs/*.md but the
    features (they have their own page), the design notes of docs/design/*.md as
    `design-<name>`, and the community files at the root."""
    sources = {"README": "README.md"}
    features = {Path(p).name for p in FEATURE_SOURCES.values()}
    pages = [(path, path.stem) for path in sorted(DOCS.glob("*.md")) if path.name not in features]
    pages += [(path, f"design-{path.stem}") for path in sorted((DOCS / "design").glob("*.md"))]
    for path, name in pages:
        source = f"docs/{path.relative_to(DOCS).as_posix()}"
        # The name becomes a path and a link of the site.
        if not DOC_NAME.fullmatch(path.stem):
            raise DocsError(f"{source}: a page's name is lowercase words and dashes")
        if name in sources:
            raise DocsError(f"{source}: /docs/{name}/ is already {sources[name]}")
        sources[name] = source
    for name in COMMUNITY:
        if (ROOT / name).is_file():
            sources[Path(name).stem.lower()] = name
    return sources


def doc_url(name: str) -> str:
    return "/docs/" if name == "README" else f"/docs/{name}/"


def site_links(repo_url: str) -> Links:
    return Links(repo_url, {source: doc_url(name) for name, source in doc_sources().items()})


def load_docs(repo_url: str) -> list[Doc]:
    sources = doc_sources()
    links = site_links(repo_url)
    md = markdown()
    placed: list[tuple[str, str, str]] = []
    for topic in nav_topics():
        for name, label in topic["pages"]:
            if name in sources:
                placed.append((name, label, topic["title"]))
    named = {name for name, _, _ in placed}
    for name in sources:
        if name not in named:
            placed.append((name, name.replace("-", " ").capitalize(), "More"))
    docs = []
    for name, label, topic in placed:
        source = sources[name]
        rendered = render_markdown(md, (ROOT / source).read_text(), source, links)
        docs.append(Doc(name, source, doc_url(name), label, topic, rendered))
    return docs


def description(doc: Doc) -> str:
    """The page's opening words, its "What it does" row on most pages."""
    words = re.sub(r"\s+", " ", " ".join(doc.rendered.sections[0].text)).strip()
    words = words.removeprefix("What it does ").strip()
    if len(words) > 160:
        words = words[:157].rsplit(" ", 1)[0] + "…"
    return words or doc.label


def search_index(docs: list[Doc]) -> list[dict[str, str]]:
    entries = []
    for doc in docs:
        title = doc.title
        for section in doc.rendered.sections:
            words = re.sub(r"\s+", " ", " ".join(section.text)).strip()
            if not words and not section.heading:
                continue
            anchor = f"#{section.anchor}" if section.anchor else ""
            entries.append({"p": title, "h": section.heading, "u": doc.url + anchor, "t": words})
    return entries


def nav_html(docs: list[Doc], current: Doc | None) -> str:
    out: list[str] = [
        '<p class="docs-all"><a href="/en/features/">Every feature, by category</a></p>'
    ]
    topic = None
    for doc in docs:
        if doc.topic != topic:
            if topic is not None:
                out.append("</ul>")
            topic = doc.topic
            out.append(f"<h2>{html.escape(topic)}</h2><ul>")
        mark = ' aria-current="page"' if doc is current else ""
        url = html.escape(doc.url, quote=True)
        out.append(f'<li><a href="{url}"{mark}>{html.escape(doc.label)}</a></li>')
    out.append("</ul>")
    return "\n".join(out)


def toc_html(doc: Doc) -> str:
    if len(doc.rendered.toc) < 2:
        return ""
    items = []
    for section in doc.rendered.toc:
        css = ' class="sub"' if section.level == 3 else ""
        items.append(
            f'<li{css}><a href="#{html.escape(section.anchor)}">'
            f"{html.escape(section.heading)}</a></li>"
        )
    return (
        '<nav class="toc" aria-labelledby="toc-title"><h2 id="toc-title">On this page</h2>'
        f"<ul>{''.join(items)}</ul></nav>"
    )


def pager_html(docs: list[Doc], index: int) -> str:
    parts = []
    if index > 0:
        prev = docs[index - 1]
        parts.append(
            f'<a class="prev" href="{html.escape(prev.url, quote=True)}"><span>Previous</span>'
            f"{html.escape(prev.label)}</a>"
        )
    if index + 1 < len(docs):
        nxt = docs[index + 1]
        parts.append(
            f'<a class="next" href="{html.escape(nxt.url, quote=True)}"><span>Next</span>'
            f"{html.escape(nxt.label)}</a>"
        )
    return f'<nav class="pager" aria-label="Pages">{"".join(parts)}</nav>'


def copy_assets(out: Path) -> list[str]:
    copied = []
    for path in sorted(DOCS.rglob("*")):
        if path.is_file() and path.suffix.lower() in ASSET_SUFFIXES and not path.is_symlink():
            target = out / "docs" / path.relative_to(DOCS)
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(path.read_bytes())
            copied.append(str(path.relative_to(ROOT)))
    return copied


def main(argv: list[str] | None = None) -> int:
    args = sys.argv[1:] if argv is None else argv
    if not args or args[0] != "readme":
        print(__doc__.strip().splitlines()[-1].strip(), file=sys.stderr)
        return 2
    page = load_features("en")
    current = README.read_text()
    wanted = readme_with_overview(current, readme_overview(page, "https://lineup-agent.tech"))
    if "--check" in args:
        if wanted != current:
            print("README.md is behind docs/features.md: run python3 site/docsite.py readme")
            return 1
        return 0
    README.write_text(wanted)
    print(f"README.md: {len(page.categories)} categories, {len(page.features)} features")
    return 0


if __name__ == "__main__":
    sys.exit(main())
