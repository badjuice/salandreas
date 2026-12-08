"""Generates the game's own texture pack (assets/textures/grid/): no third-party pixels.

Style: the "prototype grid" look of level-blockout shooters (flat colour, thick dark grid lines
with cross marks where they meet, thin sub-grid, a small size label in the corner, a lighter
or darker band along the bottom of walls), plus the street surfaces of a Cape Verdean town:
  - wall_<palette>.png       3 m x 3 m wall tile (one storey): 6 x 6 squares of 50 cm ("512"
                             units, 2 x 2 = 4 to the square metre) + one window
  - band_<palette>.png       the plinth band along the bottom of a wall (same palette, shifted)
  - roof_grid.png            flat roofs, 4 m tile
  - asphalt.png              road surface, 4 m tile: grey aggregate, fine cracks, tar patches
  - calcada.png              calçada portuguesa, 2 m tile: small white limestone and black
                             basalt setts laid in the classic wave pattern
  - calcada_<pattern>.png    variants: diagonal bands, black diamonds (xadrez), rings (flores),
                             a lattice (malha)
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
    "teal": (58, 148, 136),
    "mint": (138, 212, 172),
    "orange": (242, 166, 40),
    "terracotta": (206, 98, 72),
    "sand": (222, 178, 118),
    "cream": (232, 222, 196),
    "lavender": (128, 128, 204),
    "sky": (112, 176, 216),
    "ochre": (214, 150, 52),
    "rose": (218, 128, 120),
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


def _nodes(img, cells, half, color):
    """Solid squares on every crossing of a `cells` grid (wrapping at the edges)."""
    d = ImageDraw.Draw(img)
    n = img.size[0]
    step = n / cells
    for i in range(cells + 1):
        for j in range(cells + 1):
            x, y = round(i * step), round(j * step)
            for ox in (-n, 0, n):
                for oy in (-n, 0, n):
                    d.rectangle([x + ox - half, y + oy - half, x + ox + half, y + oy + half], fill=color)


# blocky 3x5 digits for the size labels, as on the blockout textures
DIGITS = {
    "0": ["111", "101", "101", "101", "111"], "1": ["010", "110", "010", "010", "111"],
    "2": ["111", "001", "111", "100", "111"], "3": ["111", "001", "111", "001", "111"],
    "4": ["101", "101", "111", "001", "001"], "5": ["111", "100", "111", "001", "111"],
    "6": ["111", "100", "111", "101", "111"], "7": ["111", "001", "010", "010", "010"],
    "8": ["111", "101", "111", "101", "111"], "9": ["111", "101", "111", "001", "111"],
}


def _blocky(d, x, y, text, px, color):
    """Draw `text` in the blocky pixel digits, `px` pixels per font pixel; returns the width."""
    for ch in text:
        rows = DIGITS.get(ch)
        if rows:
            for r, row in enumerate(rows):
                for c, bit in enumerate(row):
                    if bit == "1":
                        d.rectangle([x + c * px, y + r * px, x + (c + 1) * px - 1, y + (r + 1) * px - 1], fill=color)
        x += 4 * px
    return x


CELL = 192           # px per 50 cm square (the "512" unit: 2 x 2 of them make a square metre)


def _blockout(base, cells, major=2, label="512", window=None):
    """The level-blockout tile, `cells` squares of 50 cm a side: flat colour with a soft
    vertical gradient, a thick dark line between squares, a thicker one every metre (`major`
    squares) with solid blocks where they cross, and the size label in blocky digits in the
    top-left and bottom-right corner of every square. window = (col0, row0, col1, row1) in
    squares: a dark window framed in the line colour."""
    size = cells * CELL
    img = Image.new("RGB", (size, size), base)
    arr = np.asarray(img, np.float32)
    # each square a little lighter towards its bottom, plus the whole tile
    yy = np.arange(size)
    grad = 0.95 + 0.07 * ((yy % CELL) / CELL) + 0.04 * (yy / size)
    img = Image.fromarray(np.clip(arr * grad[:, None, None], 0, 255).astype(np.uint8))
    d = ImageDraw.Draw(img)
    line = _shade(base, 0.42)
    if label:
        for i in range(cells):
            for j in range(cells):
                x0, y0 = i * CELL, j * CELL
                _blocky(d, x0 + 18, y0 + 18, label, 5, _shade(base, 0.55))
                _blocky(d, x0 + CELL - 18 - 74, y0 + CELL - 18 - 25, label, 5, _shade(base, 0.55))
    _grid(img, cells, line, 10)
    _nodes(img, cells, 10, line)
    _grid(img, max(1, cells // major), LINE, 16)
    _nodes(img, max(1, cells // major), 22, LINE)
    if window:
        c0, r0, c1, r1 = window
        wx0, wy0, wx1, wy1 = int(c0 * CELL), int(r0 * CELL), int(c1 * CELL), int(r1 * CELL)
        d.rectangle([wx0 - 10, wy0 - 10, wx1 + 10, wy1 + 10], fill=LINE)
        d.rectangle([wx0, wy0, wx1, wy1], fill=(40, 56, 70))
        mx = (wx0 + wx1) // 2
        d.rectangle([mx - 5, wy0, mx + 5, wy1], fill=LINE)
        d.polygon([(wx0 + 14, wy0 + 14), (wx0 + 120, wy0 + 14), (wx0 + 14, wy0 + 190)], fill=(70, 92, 108))
    return img


def _save_grain(img, rng, name, amount=2.0):
    arr = _grain(np.asarray(img, np.float32), rng, amount)
    Image.fromarray(arr.astype(np.uint8)).save(OUT / name)


def wall(name, base, rng):
    # 3 m x 3 m (one storey): 6 x 6 squares, a 1 m x 1.25 m window
    _save_grain(_blockout(base, 6, window=(2, 1.5, 4, 4)), rng, f"wall_{name}.png")
    # band: the lighter (or, for light walls, darker) strip along the bottom of the walls
    lum = sum(base) / 3
    band = _shade(base, 1.32 if lum < 150 else 0.8)
    if name == "teal":
        band = PALETTES["mint"]
    _save_grain(_blockout(band, 6), rng, f"band_{name}.png")


def floor(name, base, rng):
    """Blockout floor for the dev islets: 2 m tile (4 x 4 squares), heavy lines every metre
    so the gym stays measurable."""
    _save_grain(_blockout(base, 4), rng, f"floor_{name}.png")


def roof(rng, size=512):
    base = (120, 116, 110)
    img = Image.new("RGB", (size, size), base)
    _grid(img, 4, _shade(base, 0.86), 2)
    _grid(img, 1, (40, 40, 42), 6, cross=22, cross_w=6)
    _blocky(ImageDraw.Draw(img), 16, size - 36, "400", 5, (40, 40, 42))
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


def _calcada_pattern(name, sx, sy, size):
    """True where a sett is black basalt, for each calçada pattern (positions in px; the tile
    is 2 m = `size` px and every pattern repeats within it)."""
    u, v = sx / size, sy / size            # 0..1 over the tile
    T = math.tau
    if name == "ondas":                    # the classic wave ("mar largo")
        wave = np.sin(u * T * 2 + 1.3 * np.sin(v * T)) * 0.5 + 0.5
        return np.abs(((v * 4 + wave * 0.9) % 1.0) - 0.5) < 0.16
    if name == "diagonal":                 # bands at 45 degrees
        return ((u + v) * 4 % 1.0) < 0.28
    if name == "xadrez":                   # black diamonds on white (rotated chequer)
        a, b = (u + v) * 4, (u - v) * 4
        return ((np.floor(a) + np.floor(b)) % 2) == 0
    if name == "flores":                   # rings with a dot in the middle, on a 1 m grid
        cu, cv = (u * 2) % 1.0 - 0.5, (v * 2) % 1.0 - 0.5
        r = np.hypot(cu, cv)
        return (np.abs(r - 0.33) < 0.05) | (r < 0.08)
    if name == "malha":                    # white with a black lattice and corner squares
        cu, cv = (u * 2) % 1.0, (v * 2) % 1.0
        line = (np.abs(cu - 0.5) > 0.46) | (np.abs(cv - 0.5) > 0.46)
        return line | ((np.abs(cu - 0.5) < 0.08) & (np.abs(cv - 0.5) < 0.08))
    raise ValueError(name)


CALCADA = ["ondas", "diagonal", "xadrez", "flores", "malha"]


def calcada(rng, pattern="ondas", size=1024):
    # 2 m tile, setts of about 6 cm (32 px), small white limestone and black basalt
    stone = 32
    ids, cx, cy, edge = _setts(size, stone, rng, 0.22)
    n = size // stone
    sx, sy = cx.ravel()[ids], cy.ravel()[ids]
    band = _calcada_pattern(pattern, sx, sy, size)
    tone = rng.uniform(0.9, 1.05, n * n)[ids]
    white = np.stack([232 * tone, 228 * tone, 214 * tone], -1)
    black = np.stack([48 * tone, 48 * tone, 50 * tone], -1)
    arr = np.where(band[..., None], black, white)
    # rounded stone edges, dark joints with sand in them
    joint = edge < 3.0
    arr = np.where(joint[..., None], np.array([150, 140, 120]), arr * (0.86 + 0.14 * np.clip(edge / 8, 0, 1))[..., None])
    arr = arr + rng.normal(0, 4.0, arr.shape[:2])[..., None]
    name = "calcada.png" if pattern == "ondas" else f"calcada_{pattern}.png"
    Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8)).save(OUT / name)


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
    for name in ("orange", "terracotta", "sand"):
        floor(name, PALETTES[name], rng)
    _blockout((214, 160, 108), 2).save(OUT / "crate.png")      # 1 m crate face
    asphalt(rng)
    for pat in CALCADA:
        calcada(rng, pat)
    cobble(rng)
    (OUT / "README.md").write_text(
        "Generated by tools/make_textures.py (original, CC0 like the rest of the game's own art).\n")
    print(f"textures: {len(PALETTES)} wall palettes, roof, asphalt, calçada, cobble -> {OUT}")


if __name__ == "__main__":
    main()
