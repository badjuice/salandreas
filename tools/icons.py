#!/usr/bin/env python3
"""Weapon icons from the icon sheets (Gemini-generated, white icons with a black outline on
coloured tiles): each tile is cut out as the white shape and its outline on a transparent
background, 256 px square, into assets/ui/icons/<weapon>.png. The game draws them over the
weapon's own colour (WeaponCatalog `color`).

Usage:
  tools/.venv/bin/python tools/icons.py --src ~/Downloads            # the icons in PICK
  tools/.venv/bin/python tools/icons.py --src ~/Downloads --sheet j45 # a contact sheet to pick from
See WEAPONS-TODO.md for the sheet names and which tile is which.
"""
import argparse, sys
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
SHEETS = {
    "j45": ("Gemini_Generated_Image_j45icuj45icuj45i.jpeg", [42 + 129.35 * i for i in range(10)], [50, 191, 332, 474, 616], 96, 92),
    "v8x": ("Gemini_Generated_Image_v8xqa3v8xqa3v8xq.jpeg", [42 + 129.35 * i for i in range(10)], [50, 191, 332, 474, 616], 96, 92),
    "qc4": ("Gemini_Generated_Image_qc4qs9qc4qs9qc4q.jpeg", [52 + 220.2 * i for i in range(6)], [47, 222, 398, 574], 140, 136),
}

SRC = Path(".")
# weapon id -> (sheet, row, column); nightstick, molotov, bottle and stone are drawn SVGs
PICK = {"fists": ("qc4", 1, 5), "pistol": ("j45", 0, 0), "smg": ("j45", 1, 0), "assault_rifle": ("j45", 2, 2),
        "lmg": ("j45", 3, 9), "sniper": ("j45", 3, 0), "grenade": ("j45", 4, 1)}


def cut(sheet, r, c, size=256):
    path, xs, ys, w, h = SHEETS[sheet]
    im = Image.open(SRC / path).convert("RGB")
    m = int(w * 0.16)
    box = (int(xs[c]) - m, ys[r] - m, int(xs[c]) + w + m, ys[r] + h + m)
    t = im.crop(box)
    k = size / max(t.size)
    t = t.resize((round(t.size[0] * k), round(t.size[1] * k)), Image.LANCZOS)
    a = np.asarray(t).astype(float) / 255
    mx, mn = a.max(2), a.min(2)
    sat = (mx - mn) / np.maximum(mx, 1e-3)
    white = (mx > 0.62) & (sat < 0.28)
    wim = Image.fromarray((white * 255).astype(np.uint8))
    # keep only the big white parts (the icon), drop specks
    wim = wim.filter(ImageFilter.MedianFilter(3))
    near = np.asarray(wim.filter(ImageFilter.MaxFilter(int(size * 0.045) | 1))) > 0
    dark = mx < 0.28
    outline = near & dark
    white = np.asarray(wim) > 0
    out = np.zeros(a.shape[:2] + (4,), np.uint8)
    lum = np.clip((a.mean(2) - 0.55) / 0.45, 0, 1)
    shade = (200 + 55 * lum).astype(np.uint8)
    out[white] = np.stack([shade, shade, shade, np.full_like(shade, 255)], -1)[white]
    out[outline] = (0, 0, 0, 255)
    img = Image.fromarray(out, "RGBA")
    # soften the alpha edge a touch
    al = img.split()[3].filter(ImageFilter.GaussianBlur(0.6))
    img.putalpha(al)
    bb = img.getbbox()
    img = img.crop(bb)
    sq = Image.new("RGBA", (size, size))
    k = (size * 0.94) / max(img.size)
    img = img.resize((max(1, round(img.size[0] * k)), max(1, round(img.size[1] * k))), Image.LANCZOS)
    sq.paste(img, ((size - img.size[0]) // 2, (size - img.size[1]) // 2), img)
    return sq

def contact_sheet(sheet, out):
    _, xs, ys, _, _ = SHEETS[sheet]
    T = 128
    cs = Image.new("RGB", (len(xs) * (T + 8), len(ys) * (T + 22)), (70, 90, 120))
    d = ImageDraw.Draw(cs)
    for r in range(len(ys)):
        for c in range(len(xs)):
            ic = cut(sheet, r, c, 256).resize((T, T), Image.LANCZOS)
            x, y = c * (T + 8), r * (T + 22)
            cs.paste(ic, (x, y + 18), ic)
            d.text((x + 3, y + 3), f"{sheet} r{r}c{c}", fill=(255, 255, 0))
    cs.save(out)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", required=True, help="folder holding the sheets")
    ap.add_argument("--sheet", help="write a labelled contact sheet of this sheet instead")
    ap.add_argument("--out", default=str(Path(__file__).resolve().parent.parent / "assets/ui/icons"))
    a = ap.parse_args()
    SRC = Path(a.src).expanduser()
    if a.sheet:
        contact_sheet(a.sheet, Path(a.out) / f"sheet_{a.sheet}.png")
    else:
        for wid, (s, r, c) in PICK.items():
            cut(s, r, c, 256).save(Path(a.out) / f"{wid}.png")
            print(wid)
