#!/usr/bin/env python3
"""Reading the client's localization tables by LANGUAGE COLUMN NAME, never by position.

The client ships texts.csv (``Name,EN,comments``), texts_patch.csv and per-language
files such as ru.csv (``TID,RU``). Every tool that needs item names reads them through
read_texts(path, "EN"): the column is found by its header, so a reordered table, an
extra language column or a file without English never yields text in another
language. A missing column gives {} (and the caller keeps its English fallback).

  python3 tools/private_assets/texts_lang.py --self-test     (synthetic tables only)
"""
from __future__ import annotations

import csv
import io
import re
import sys
from pathlib import Path

CYRILLIC = re.compile("[Ѐ-ԯ]")


def parse_texts(text: str, lang: str = "EN") -> dict[str, str]:
    """TID -> text of column `lang` (header match, case-insensitive) from CSV text.
    Rows without a TID_ key or with an empty / <TODO:> value are skipped."""
    rows = list(csv.reader(io.StringIO(text)))
    if not rows:
        return {}
    header = [h.strip().upper() for h in rows[0]]
    want = lang.strip().upper()
    if want not in header:
        return {}
    col = header.index(want)
    out: dict[str, str] = {}
    for row in rows[1:]:
        if len(row) <= col or not row or not row[0].startswith("TID_"):
            continue
        v = row[col].replace("<TODO:>", "").strip()
        if v:
            out[row[0]] = v
    return out


def read_texts(path: Path, lang: str = "EN") -> dict[str, str]:
    """parse_texts() of a file ({} when it does not exist)."""
    p = Path(path)
    if not p.is_file():
        return {}
    return parse_texts(p.read_text(encoding="utf-8", errors="replace"), lang)


def is_english(name: str) -> bool:
    """A usable English display name: not empty, no Cyrillic, not a raw text key."""
    t = (name or "").strip()
    return bool(t) and not t.startswith("TID_") and not CYRILLIC.search(t)


def self_test() -> int:
    fails: list[str] = []

    def check(cond: bool, what: str) -> None:
        print(("  ok   " if cond else "  FAIL ") + what)
        if not cond:
            fails.append(what)

    ru = "Лесная тропа"   # made-up Russian text
    first = "Name,EN,comments\nstring,string,string\nTID_A,Made-up bench,\nTID_B,<TODO:>,\n"
    later = "Name,RU,DE,EN\nstring,string,string,string\nTID_A,%s,Bank,Made-up bench\n" % ru
    no_en = "TID,RU\nstring,string\nTID_A,%s\n" % ru
    lower = "name,en\nTID_A,Made-up bench\n"
    check(parse_texts(first) == {"TID_A": "Made-up bench"}, "English as the first language column")
    check(parse_texts(later) == {"TID_A": "Made-up bench"}, "English as a later column (Russian and German before it)")
    check(parse_texts(no_en) == {}, "a table without English gives nothing, never the Russian column")
    check(parse_texts(lower) == {"TID_A": "Made-up bench"}, "header case does not matter")
    check(parse_texts(later, "RU") == {"TID_A": ru}, "other languages only when asked for by name")
    check(parse_texts("") == {} and parse_texts("Name\n") == {}, "empty or header-only tables")
    check(not is_english(ru) and not is_english("") and not is_english("TID_X") and is_english("Leafy path"),
          "is_english: Cyrillic, empty and raw keys are not names")
    print("texts_lang self-test: %d/%d checks passed" % (7 - len(fails), 7))
    return 1 if fails else 0


if __name__ == "__main__":
    if "--self-test" in sys.argv:
        sys.exit(self_test())
    print(__doc__)
