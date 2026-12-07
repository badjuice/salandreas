"""Generates the game's own texture pack (assets/textures/grid/): no third-party pixels.

Style: the "prototype grid" look of level-blockout shooters (flat colour, thick dark grid lines
with cross marks where they meet, thin sub-grid, a small size label in the corner, a lighter
or darker band along the bottom of walls), plus the street surfaces of a Cape Verdean town:
  - wall_<palette>.png       3 m x 3 m wall tile (one storey): grid + one window
  - band_<palette>.png       the plinth band along the bottom of a wall (same palette, shifted)
  - roof_grid.png            flat roofs, 4 m tile
  - asphalt.png              road surface, 4 m tile: grey aggregate, fine cracks, tar patches
  - calcada.png              calçada portuguesa, 2 m tile: small white limestone and black
                             basalt setts laid in the classic wave pattern
  - cobble.png               grey basalt cobbles, 2 m tile, for the plain sidewalks
Everything tiles seamlessly. Run:  tools/.venv/bin/python tools/make_textures.py
"""
import math
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

OUT = Path(__file__).resolve().parent.parent / "assets" / "textures" / "grid"
SEED = 1505

# name: wall colour (the band along the bottom is derived from it)
PALETTES = {
    "teal": (92, 158, 140),
    "mint": (150, 204, 168),
    "orange": (236, 158, 52),
    "terracotta": (200, 108, 78),
    "sand": (220, 192, 140),
    "cream": (236, 224, 192),
    "lavender": (150, 148, 206),
    "sky": (140, 184, 214),
    "ochre": (206, 162, 72),
    "rose": (214, 150, 150),
}
LINE = (22, 22, 24)


def _shade(c, k):
    return tuple(int(max(0, min(255, v * k))) for v in c)


def _font(size):
    try:
        return ImageFont.load_default(size=size)
    except TypeError:
        return ImageFont.load_default()


def _grid(img, cells, color, width, cross=0, cross_w=0):
    """Lines every size/cells px (wrapping at the edges so the tile repeats), with a + mark
    at every crossing."""
    d = ImageDraw.Draw(img)
    n = img.size[0]
    step = n / cells
    for k in range(cells + 1):
        p = round(k * step)
        for q in (p - n, p, p + n):
            d.rectangle([q - width // 2, 0, q + (width - 1) // 2, n], fill=color)
            d.rectangle([0, q - width // 2, n, q + (width - 1) // 2], fill=color)
    if cross:
        for i in range(cells + 1):
            for j in range(cells + 1):
                x, y = round(i * step), round(j * step)
                for ox in (-n, 0, n):
                    for oy in (-n, 0, n):
                        cx, cy = x + ox, y + oy
                        d.rectangle([cx - cross, cy - cross_w, cx + cross, cy + cross_w], fill=color)
                        d.rectangle([cx - cross_w, cy - cross, cx + cross_w, cy + cross], fill=color)


def _grain(arr, rng, amount):
    noise = rng.normal(0.0, amount, arr.shape[:2])[..., None]
    return np.clip(arr + noise, 0, 255)


def wall(name, base, rng, size=512):
    img = Image.new("RGB", (size, size), base)
    # sub-grid: thin lines in a slightly darker shade, 4 per tile side (75 cm)
    _grid(img, 4, _shade(base, 0.82), 2)
    # main grid: the tile edge (one storey, 3 m) thick and dark, + marks at the corners
    _grid(img, 1, LINE, 7, cross=26, cross_w=7)
    d = ImageDraw.Draw(img)
    # window: dark glass in a light frame, upper middle of the storey, with a sill
    wx0, wx1 = int(size * 0.34), int(size * 0.66)
    wy0, wy1 = int(size * 0.22), int(size * 0.62)
    d.rectangle([wx0 - 10, wy0 - 10, wx1 + 10, wy1 + 10], fill=_shade(base, 1.18))
    d.rectangle([wx0, wy0, wx1, wy1], fill=(46, 62, 74))
    d.rectangle([(wx0 + wx1) // 2 - 3, wy0, (wx0 + wx1) // 2 + 3, wy1], fill=_shade(base, 1.18))
    d.rectangle([wx0, (wy0 + wy1) // 2 - 3, wx1, (wy0 + wy1) // 2 + 3], fill=_shade(base, 1.18))
    d.rectangle([wx0 - 18, wy1 + 10, wx1 + 18, wy1 + 20], fill=_shade(base, 0.7))
    # sky reflection on the glass
    d.polygon([(wx0 + 6, wy0 + 6), (wx0 + 40, wy0 + 6), (wx0 + 6, wy0 + 60)], fill=(78, 98, 112))
    # size label, as blockout textures have
    d.text((18, size - 44), "300", fill=LINE, font=_font(26))
    arr = _grain(np.asarray(img, np.float32), rng, 3.0)
    Image.fromarray(arr.astype(np.uint8)).save(OUT / f"wall_{name}.png")
    # band: same grid, the colour pushed lighter for dark walls and darker for light ones
    lum = sum(base) / 3
    band = _shade(base, 1.22 if lum < 150 else 0.78)
    img = Image.new("RGB", (size, size), band)
    _grid(img, 4, _shade(band, 0.85), 2)
    _grid(img, 1, LINE, 7, cross=26, cross_w=7)
    arr = _grain(np.asarray(img, np.float32), rng, 3.0)
    Image.fromarray(arr.astype(np.uint8)).save(OUT / f"band_{name}.png")


def roof(rng, size=512):
    base = (120, 116, 110)
    img = Image.new("RGB", (size, size), base)
    _grid(img, 4, _shade(base, 0.86), 2)
    _grid(img, 1, (40, 40, 42), 6, cross=22, cross_w=6)
    ImageDraw.Draw(img).text((16, size - 40), "400", fill=(40, 40, 42), font=_font(24))
    arr = _grain(np.asarray(img, np.float32), rng, 5.0)
    Image.fromarray(arr.astype(np.uint8)).save(OUT / "roof_grid.png")


def _tile_noise(size, cell, rng):
    """Smooth value noise that tiles (bilinear over a wrapped random lattice)."""
    n = max(1, size // cell)
    g = rng.random((n, n))
    y, x = np.mgrid[0:size, 0:size] / cell
    x0, y0 = np.floor(x).astype(int), np.floor(y).astype(int)
    fx, fy = x - x0, y - y0
    fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
    a = g[y0 % n, x0 % n]
    b = g[y0 % n, (x0 + 1) % n]
    c = g[(y0 + 1) % n, x0 % n]
    d = g[(y0 + 1) % n, (x0 + 1) % n]
    return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy


def asphalt(rng, size=1024):
    # tar grey, broken up by big soft patches (repairs, wear), aggregate speckles, cracks
    big = _tile_noise(size, 256, rng) * 0.6 + _tile_noise(size, 64, rng) * 0.4
    v = 66 + (big - 0.5) * 22
    speck = rng.random((size, size))
    v = np.where(speck > 0.985, v + rng.uniform(25, 60, (size, size)), v)
    v = np.where(speck < 0.02, v - 14, v)
    v = v + rng.normal(0, 4.0, (size, size))
    arr = np.stack([v, v * 1.01, v * 1.04], axis=-1)
    img = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8))
    d = ImageDraw.Draw(img)
    for _ in range(9):
        x, y = rng.uniform(0, size, 2)
        a = rng.uniform(0, math.tau)
        pts = [(x, y)]
        for _k in range(rng.integers(8, 20)):
            a += rng.normal(0, 0.6)
            x, y = x + math.cos(a) * 9, y + math.sin(a) * 9
            pts.append((x % size, y % size))
        for p0, p1 in zip(pts, pts[1:]):
            if abs(p0[0] - p1[0]) < 50 and abs(p0[1] - p1[1]) < 50:
                d.line([p0, p1], fill=(38, 38, 40), width=2)
    img.save(OUT / "asphalt.png")


def _setts(size, stone, rng, jitter):
    """Voronoi-ish setts: each pixel takes its nearest jittered lattice point; returns the cell
    id grid, the cell centres and the distance to the nearest joint (for mortar lines)."""
    n = size // stone
    cx = (np.arange(n)[None, :] + 0.5 + rng.uniform(-jitter, jitter, (n, n))) * stone
    cy = (np.arange(n)[:, None] + 0.5 + rng.uniform(-jitter, jitter, (n, n))) * stone
    yy, xx = np.mgrid[0:size, 0:size]
    best = np.full((size, size), 1e9)
    second = np.full((size, size), 1e9)
    ids = np.zeros((size, size), int)
    gi, gj = yy // stone, xx // stone
    for di in (-1, 0, 1):
        for dj in (-1, 0, 1):
            i = (gi + di) % n
            j = (gj + dj) % n
            px = cx[i, j] + np.where(gj + dj < 0, -size, np.where(gj + dj >= n, size, 0))
            py = cy[i, j] + np.where(gi + di < 0, -size, np.where(gi + di >= n, size, 0))
            dd = np.hypot(xx - px, yy - py)
            closer = dd < best
            second = np.where(closer, best, np.minimum(second, dd))
            ids = np.where(closer, i * n + j, ids)
            best = np.where(closer, dd, best)
    return ids, cx, cy, (second - best)


def calcada(rng, size=1024):
    # 2 m tile, setts of about 6 cm (31 px); the wave: bands of black basalt across white
    # limestone, the classic "mar largo" pattern of Portuguese pavements
    stone = 32
    ids, cx, cy, edge = _setts(size, stone, rng, 0.22)
    n = size // stone
    flat_cx, flat_cy = cx.ravel(), cy.ravel()
    sx, sy = flat_cx[ids], flat_cy[ids]
    t = sy / size * math.tau
    wave = np.sin(sx / size * math.tau * 2 + 1.3 * np.sin(t * 1.0)) * 0.5 + 0.5
    band = np.abs(((sy / size * 4 + wave * 0.9) % 1.0) - 0.5) < 0.16
    tone = rng.uniform(0.9, 1.05, n * n)[ids]
    white = np.stack([232 * tone, 228 * tone, 214 * tone], -1)
    black = np.stack([48 * tone, 48 * tone, 50 * tone], -1)
    arr = np.where(band[..., None], black, white)
    # rounded stone edges, dark joints with sand in them
    joint = edge < 3.0
    arr = np.where(joint[..., None], np.array([150, 140, 120]), arr * (0.86 + 0.14 * np.clip(edge / 8, 0, 1))[..., None])
    arr = arr + rng.normal(0, 4.0, arr.shape[:2])[..., None]
    Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8)).save(OUT / "calcada.png")


def cobble(rng, size=1024):
    stone = 52                 # ~10 cm basalt setts
    ids, cx, cy, edge = _setts(size, stone, rng, 0.3)
    n = size // stone
    tone = rng.uniform(0.75, 1.15, n * n)[ids]
    base = np.stack([104 * tone, 102 * tone, 100 * tone], -1)
    dome = np.clip(edge / 14.0, 0, 1)
    arr = base * (0.72 + 0.28 * dome)[..., None]
    arr = np.where((edge < 3.5)[..., None], np.array([70, 64, 56]), arr)
    arr = arr + rng.normal(0, 5.0, arr.shape[:2])[..., None]
    Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8)).save(OUT / "cobble.png")


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    rng = np.random.default_rng(SEED)
    for name, c in PALETTES.items():
        wall(name, c, rng)
    roof(rng)
    asphalt(rng)
    calcada(rng)
    cobble(rng)
    (OUT / "README.md").write_text(
        "Generated by tools/make_textures.py (original, CC0 like the rest of the game's own art).\n")
    print(f"textures: {len(PALETTES)} wall palettes, roof, asphalt, calçada, cobble -> {OUT}")


if __name__ == "__main__":
    main()
