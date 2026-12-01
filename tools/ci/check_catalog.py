#!/usr/bin/env python3
"""Catalogue consistency checker: the kinds of mistakes behind missing ditch / creek
connections, non-rotatable buildings and non-English names, found before a user does.

  python3 tools/ci/check_catalog.py                      public catalogue only (CI)
  python3 tools/ci/check_catalog.py --self-test          pack / client checks on made-up data (CI)
  python3 tools/ci/check_catalog.py --pack <pack dir> [--client <client assets dir>]
                                                         + an installed private pack
                                                           and the user's client tables

ERRORS are confirmed inconsistencies (exit 1). WARNINGS need a person to look (exit 0).
The output names item ids and counts only: no client values, art or text is printed,
so the private run's summary is safe to read but still meant for local use.

Public checks
  * research says "connectable piece" but the catalogue has no connect group
  * connect style other than fence / path; a path-style piece marked rotatable
  * display names: empty, Cyrillic, raw client text keys (TID_...), unknown name_status
  * rotation with no evidence: placeable, movable items whose research rotation is unknown
    and that no item_overrides.json entry decides (warning)
Pack checks (--pack)
  * connection art (16 shapes) but no connect metadata in the catalogue, and the reverse
  * fewer than 16 connection shapes for a connecting item (warning)
  * hand-drawn mirror art for an item that can't be rotated (warning)
  * catalogue overrides: non-English names, overrides for unknown ids, additions without English names
Client checks (--client, with --pack)
  * catalogue items whose art comes from the client's connecting-piece tables
    (deco_ditches / deco_fences) but which don't connect
"""
from __future__ import annotations

import argparse
import csv
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CYR = re.compile("[Ѐ-ԯ]")
NAME_STATUSES = (None, "", "unofficial_translation", "game_text", "id_fallback")
CONNECT_TABLES = ("deco_ditches.csv", "deco_fences.csv")


def english(name: str) -> bool:
    t = (name or "").strip()
    return bool(t) and not t.startswith("TID_") and not CYR.search(t)


def load_public() -> dict:
    items = {}
    for f in sorted((ROOT / "data" / "items").glob("*.json")):
        doc = json.loads(f.read_text(encoding="utf-8"))
        for it in doc.get("items", []):
            items[it["id"]] = it
    return items


def research_by_id() -> dict:
    """catalogue id -> (research record, override entry), assigned exactly as build_catalog.py does."""
    sys.path.insert(0, str(ROOT / "tools" / "catalog"))
    import build_catalog as BC  # noqa: PLC0415
    research = json.loads((ROOT / "data" / "research" / "items_research.json").read_text(encoding="utf-8"))
    ov = json.loads((ROOT / "data" / "research" / "item_overrides.json").read_text(encoding="utf-8"))
    by_name = {k.lower(): v for k, v in ov.get("items", {}).items()}
    return {iid: (r, o) for iid, r, o, _c, _n in BC.research_items(research, by_name) if iid}


def check_public(items: dict, errs: list, warns: list) -> None:
    rec_of = research_by_id()
    for iid, it in sorted(items.items()):
        name = it.get("name", "")
        if not english(name):
            errs.append(f"{iid}: display name is not English")
        if any(CYR.search(str(t)) for t in it.get("tags", [])):
            errs.append(f"{iid}: a tag is not English (Russian names belong in aliases)")
        if CYR.search(str(it.get("notes", ""))):
            errs.append(f"{iid}: research notes contain non-English text (add a note_translations entry)")
        if it.get("name_status") not in NAME_STATUSES:
            errs.append(f"{iid}: unknown name_status {it.get('name_status')!r}")
        conn = it.get("connect") or {}
        if conn and conn.get("style") not in ("fence", "path"):
            errs.append(f"{iid}: connect style {conn.get('style')!r} is neither fence nor path")
        if conn.get("style") == "path" and it.get("flippable"):
            errs.append(f"{iid}: a path-style connecting piece is marked rotatable (pieces are chosen by neighbours)")
        rec, o = rec_of.get(iid, (None, {}))
        if rec is None:
            continue   # hand-authored extra item (planning markers)
        if "connectable piece" in (rec.get("notes") or "") and not conn:
            errs.append(f"{iid}: research says it joins its neighbours but it has no connect group")
        placeable = it.get("placeable", True) and it.get("movable", True)
        if placeable and rec.get("rotatable") is None and "flippable" not in o and not conn:
            warns.append(f"{iid}: rotation not recorded by research or overrides "
                         f"(currently {'rotatable' if it.get('flippable') else 'not rotatable'})")
        if it.get("flippable") and (o.get("flippable") is True) and not o.get("flippable_evidence"):
            warns.append(f"{iid}: made rotatable by an override without flippable_evidence")


def check_pack(items: dict, pack: Path, client: Path | None, errs: list, warns: list) -> dict:
    pj = json.loads((pack / "pack.json").read_text(encoding="utf-8"))
    sprites = pj.get("sprites", {})
    covp = pack / "catalog_overrides.json"
    cov = json.loads(covp.read_text(encoding="utf-8")) if covp.exists() else {}
    adds = cov.get("additions") or {}
    over = cov.get("items") or {}
    merged = dict(items)
    for iid, a in adds.items():
        if iid in merged:
            errs.append(f"addition {iid}: id already in the public catalogue")
        merged[iid] = a
        if not english(a.get("name", "")):
            errs.append(f"addition {iid}: name is not English")
    for iid, e in over.items():
        if iid not in merged:
            warns.append(f"override {iid}: no such catalogue item")
            continue
        if isinstance(e, dict) and "name" in e and not english(str(e["name"])):
            errs.append(f"override {iid}: name is not English")
    stats = {"connecting_with_art": 0, "mirror_art": 0, "renamed": sum(1 for e in over.values() if isinstance(e, dict) and "name" in e)}
    for key, e in sprites.items():
        it = merged.get(key)
        if it is None:
            continue
        conns = e.get("connections") or {}
        has_conn = bool(it.get("connect"))
        if conns and not has_conn:
            errs.append(f"{key}: the pack has {len(conns)} connection shapes but the catalogue doesn't connect it")
        if has_conn and not conns:
            errs.append(f"{key}: connects in the catalogue but the pack has no connection shapes")
        if has_conn and conns:
            stats["connecting_with_art"] += 1
            if len(conns) < 16:
                warns.append(f"{key}: only {len(conns)} of 16 connection shapes (the closest one is drawn for the rest)")
        if e.get("mirror"):
            stats["mirror_art"] += 1
            if not it.get("flippable"):
                warns.append(f"{key}: hand-drawn mirror art but not rotatable")
    if client is not None:
        exports = set()
        for t in CONNECT_TABLES:
            p = client / "data" / t
            if not p.exists():
                warns.append(f"client table {t} not found")
                continue
            rows = list(csv.reader(p.open(encoding="utf-8", errors="replace")))
            hdr = rows[0] if rows else []
            cols = [i for i, h in enumerate(hdr) if h == "ExportName"]
            for r in rows[2:]:
                for i in cols:
                    if i < len(r) and r[i]:
                        exports.add(r[i])
        n = 0
        for key, e in sprites.items():
            it = merged.get(key)
            src = (e.get("source") or {})
            if it is None or src.get("kind") != "apk":
                continue
            if src.get("export") in exports:
                n += 1
                if not it.get("connect"):
                    errs.append(f"{key}: its art is a connecting piece in the client but the catalogue doesn't connect it")
        stats["client_connecting_items"] = n
    return stats


def self_test() -> int:
    """The pack and client checks on a made-up pack and client table (nothing private)."""
    import tempfile  # noqa: PLC0415
    fails: list[str] = []

    def check(cond: bool, what: str) -> None:
        print(("  ok   " if cond else "  FAIL ") + what)
        if not cond:
            fails.append(what)

    items = {
        "t_ditch": {"id": "t_ditch", "name": "Made-up ditch"},                                  # art connects, item doesn't
        "t_path": {"id": "t_path", "name": "Made-up path", "connect": {"group": "t_path", "style": "path"}},
        "t_lonely": {"id": "t_lonely", "name": "Made-up rail", "connect": {"group": "t_lonely", "style": "path"}},
        "t_fence": {"id": "t_fence", "name": "Made-up fence"},                                  # client fence, no connect
        "t_mirror": {"id": "t_mirror", "name": "Made-up statue"},                               # mirror art, not rotatable
    }
    conns16 = {str(m): {"piece": f"m{m:02d}"} for m in range(16)}
    sprites = {
        "t_ditch": {"file": "a", "connections": conns16},
        "t_path": {"file": "b", "connections": dict(list(conns16.items())[:9])},
        "t_lonely": {"file": "c"},
        "t_fence": {"file": "d", "source": {"kind": "apk", "export": "made_up_fence_pole"}},
        "t_mirror": {"file": "e", "mirror": {"file": "e2"}},
    }
    cov = {"items": {"t_path": {"name": "Made-up path"}, "t_fence": {"name": "Ограда"}, "nope": {"footprint": [1, 1]}},
           "additions": {"t_add": {"id": "t_add", "name": "TID_DECO_X"}}}
    with tempfile.TemporaryDirectory() as td:
        pack, client = Path(td) / "pack", Path(td) / "client"
        pack.mkdir()
        (client / "data").mkdir(parents=True)
        (pack / "pack.json").write_text(json.dumps({"sprites": sprites}), encoding="utf-8")
        (pack / "catalog_overrides.json").write_text(json.dumps(cov, ensure_ascii=False), encoding="utf-8")
        (client / "data" / "deco_fences.csv").write_text(
            "Name,ExportName,FenceBelowExportName\nString,String,String\nMade-up fence,made_up_fence_pole,made_up_fence\n",
            encoding="utf-8")
        errs: list[str] = []
        warns: list[str] = []
        st = check_pack(items, pack, client, errs, warns)
    has = lambda lst, iid, words: any(x.startswith(iid) and words in x for x in lst)  # noqa: E731
    check(has(errs, "t_ditch", "doesn't connect"), "connection art without connect metadata is an error")
    check(has(errs, "t_lonely", "no connection shapes"), "connect metadata without connection art is an error")
    check(has(warns, "t_path", "only 9 of 16"), "a partial set of connection shapes is a warning")
    check(has(errs, "t_fence", "connecting piece in the client"), "a client fence that doesn't connect is an error")
    check(has(warns, "t_mirror", "mirror art"), "mirror art on a non-rotatable item is a warning")
    check(has(errs, "override t_fence", "not English") and has(errs, "addition t_add", "not English"),
          "non-English override names and additions are errors")
    check(has(warns, "override nope", "no such"), "an override for an unknown id is a warning")
    check(not has(errs, "t_path", "") and st.get("renamed") == 2, "a clean connecting item raises nothing")
    print("check_catalog self-test: %d/%d checks passed" % (8 - len(fails), 8))
    return 1 if fails else 0


def main() -> int:
    if "--self-test" in sys.argv:
        return self_test()
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--pack", type=Path, help="installed private pack folder (pack.json, catalog_overrides.json)")
    ap.add_argument("--client", type=Path, help="client assets folder (with data/deco_ditches.csv); needs --pack")
    ap.add_argument("--max", type=int, default=40, help="lines per list (default 40)")
    a = ap.parse_args()
    errs: list[str] = []
    warns: list[str] = []
    items = load_public()
    check_public(items, errs, warns)
    stats = {}
    if a.pack:
        stats = check_pack(items, a.pack, a.client, errs, warns)
    for e in errs[: a.max]:
        print("ERROR:", e)
    if len(errs) > a.max:
        print(f"ERROR: … {len(errs) - a.max} more")
    for w in warns[: a.max]:
        print("WARNING:", w)
    if len(warns) > a.max:
        print(f"WARNING: … {len(warns) - a.max} more")
    extra = (" · pack: " + ", ".join(f"{k} {v}" for k, v in stats.items())) if stats else ""
    print(f"catalogue check: {len(items)} items, {len(errs)} errors, {len(warns)} warnings{extra}")
    return 1 if errs else 0


if __name__ == "__main__":
    sys.exit(main())
