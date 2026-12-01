"""Colour families of an image, for colour search — the same rules as the app's
ItemKeywords.color_of_pixel / color_shares (src/core/item_keywords.gd); keep them in step."""
from __future__ import annotations

import colorsys
from pathlib import Path


def color_of_pixel(r: float, g: float, b: float) -> str:
    h, s, v = colorsys.rgb_to_hsv(r, g, b)
    if s < 0.16 or (s < 0.28 and v > 0.9):
        if v > 0.82:
            return "white"
        if v < 0.22:
            return "black"
        return "grey"
    if v < 0.16:
        return "black"
    if h < 0.03 or h >= 0.95:
        return "pink" if (s < 0.5 and v > 0.75) else "red"
    if h < 0.115:
        return "brown" if (v < 0.6 or (s < 0.45 and v < 0.8)) else "orange"
    if h < 0.18:
        return "yellow" if (s >= 0.42 and v >= 0.6) else "brown"
    if h < 0.45:
        return "green"
    if h < 0.53:
        return "turquoise"
    if h < 0.72:
        return "blue"
    if h < 0.84:
        return "purple"
    return "pink"


def color_shares(path: Path, max_colors: int = 3) -> dict[str, float]:
    from PIL import Image
    try:
        im = Image.open(path).convert("RGBA")
    except OSError:
        return {}
    w, h = min(im.width, 48), min(im.height, 48)
    if (w, h) != im.size:
        im = im.resize((w, h), Image.BILINEAR)
    counts: dict[str, int] = {}
    total = 0
    for r, g, b, a in im.getdata():
        if a < 0.6 * 255:
            continue
        f = color_of_pixel(r / 255.0, g / 255.0, b / 255.0)
        counts[f] = counts.get(f, 0) + 1
        total += 1
    if total < 12:
        return {}
    out: dict[str, float] = {}
    for i, f in enumerate(sorted(counts, key=lambda k: -counts[k])):
        share = counts[f] / total
        need = 0.28 if f == "green" else 0.16
        if share >= need or (i == 0 and share >= 0.08):
            out[f] = round(share, 2)
        if len(out) >= max_colors:
            break
    return out
