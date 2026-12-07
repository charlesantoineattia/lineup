"""Whether two short texts written by different people name the same thing: an email's
subject with or without its Re: marks, a name the user says and the one an email gave."""

from __future__ import annotations

import re
import unicodedata

# Words that say what kind of thing it is, not which one (English and French).
_COMMON = {
    "with",
    "from",
    "your",
    "meeting",
    "reminder",
    "appointment",
    "avec",
    "chez",
    "dans",
    "pour",
    "rendez",
    "vous",
    "rappel",
    "reunion",
    "votre",
    "notre",
}
# Words that only join the others (English and French).
_LINKS = {"and", "for", "of", "the", "to", "a", "an"}
_LINKS |= {"au", "aux", "de", "des", "du", "en", "et", "l", "la", "le", "les", "un", "une"}
# Re:, Fwd: and their equivalents in other mail apps (TR: in French, AW: in German).
_PREFIX = re.compile(r"^\s*((re|tr|fw|fwd|aw)\s*:\s*)+", re.IGNORECASE)


def plain(text: str) -> str:
    """Lower case without accents, punctuation as spaces."""
    decomposed = unicodedata.normalize("NFKD", text.casefold())
    bare = "".join(c for c in decomposed if not unicodedata.combining(c))
    return " ".join(re.sub(r"[^a-z0-9]+", " ", bare).split())


def key_words(text: str) -> set[str]:
    """The words that tell one thing from another: names and places, not dates."""
    return {w for w in plain(text).split() if len(w) >= 4 and not w.isdigit() and w not in _COMMON}


def alike(first: str | None, second: str | None) -> bool:
    """Same text once plain, or sharing a word that tells things apart."""
    if not first or not second:
        return False
    if plain(first) == plain(second):
        return True
    return bool(key_words(first) & key_words(second))


def subject_key(subject: str) -> str:
    """An email's subject without its Re:/Fwd: marks, for the thread it belongs to."""
    return plain(_PREFIX.sub("", subject or ""))


def same_name(first: str | None, second: str | None) -> bool:
    """Stricter than alike, for things without a day to tell them apart (a reminder):
    the same text once plain, or every word of one found in the other."""
    if not first or not second:
        return False
    if plain(first) == plain(second):
        return True
    short, long = sorted((_words(first), _words(second)), key=len)
    return bool(short) and short <= long


def _words(text: str) -> set[str]:
    return {w for w in plain(text).split() if w not in _LINKS}
