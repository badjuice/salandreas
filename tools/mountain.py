"""Morro Curral: rugged, hard-to-climb rock instead of the smooth 30 m DTM hill.

On the high ground around the peak (away from roads, the summit trail and buildings):
  - ridged noise roughens the surface (gullies and spurs)
  - broken bands of rock cliffs follow the contour lines: steep risers (too steep to walk up)
    with scree ledges between them; gaps in the bands leave a few scramble routes
Roads, the trail and the buildings on top (radio mast) keep their ground, so the road and the
trail stay the easy ways up.
Returns a 0..1 "rock" mask on the heightmap grid for the terrain shader (rock colours).
"""
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

RADIUS = 330.0           # mountain influence around the peak (m)
LOW, HIGH = 14.0, 30.0   # elevation where the rugged look fades in (m above the lowest ground)
NOISE_AMP = 5.0          # ridged noise amplitude (m)
BAND = 6.0               # vertical spacing of the cliff bands (m)
RISER = (0.72, 0.86)     # part of each band that is cliff (fraction of BAND)
PROTECT_ROAD = 7.0       # untouched margin beside roads / the trail (m, beyond the road edge)
PROTECT_BUILDING = 9.0   # untouched margin around buildings (m)
BLEND = 10.0             # soft transition outside the protected margin (m)
SEED = 8128
# scramble routes: corridors straight up to the summit where the cliff bands break (bearings in
# degrees, atan2(z, x) from the peak; east, south-south-west, north-west), and their half width
ROUTES = (0.0, -110.0, 135.0)
ROUTE_HALF = 7.0


def _noise(shape, cell, rng):
    """Smooth value noise in 0..1 with features about `cell` samples across."""
    rows, cols = shape
    small = rng.uniform(0, 1, (max(2, rows // cell + 3), max(2, cols // cell + 3))).astype(np.float32)
    big = Image.fromarray(small, "F").resize((cols + 3 * cell, rows + 3 * cell), Image.BICUBIC)
    a = np.asarray(big)[cell:cell + rows, cell:cell + cols]
    return np.clip(a, 0, 1)


def _fbm(shape, cells, rng):
    total, norm = np.zeros(shape, np.float32), 0.0
    for k, cell in enumerate(cells):
        amp = 0.5 ** k
        total += amp * _noise(shape, cell, rng)
        norm += amp
    return total / norm


def _smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def apply(hm, origin, step, peak, buildings, roads, log):
    """Reshapes hm (in place) round the peak; returns the rock mask (full size). Works on the
    square round the peak only (the noise square: nothing changes outside it): on the whole
    grid it held some 18 full-size float64 arrays, 2.5 GB on the 10 km map with Palmeira."""
    rows, cols = hm.shape
    ox, oz = origin
    N = int(np.ceil(2 * RADIUS / step)) + 8
    r0 = int(round((peak[1] - oz) / step)) - N // 2
    c0 = int(round((peak[0] - ox) / step)) - N // 2
    rs, re = max(r0, 0), min(r0 + N, rows)
    cs, ce = max(c0, 0), min(c0 + N, cols)
    rock = np.zeros(hm.shape, np.float32)
    if re <= rs or ce <= cs:
        log("mountain: the peak is off the map; nothing reshaped")
        return rock
    sub = hm[rs:re, cs:ce]          # a view: _apply writes the new ground straight into hm
    rock[rs:re, cs:ce] = _apply(sub, (ox + cs * step, oz + rs * step), step, peak, buildings, roads, log)
    return rock


def _apply(hm, origin, step, peak, buildings, roads, log):
    rng = np.random.default_rng(SEED)
    rows, cols = hm.shape
    ox, oz = origin
    gx, gz = np.meshgrid(ox + np.arange(cols) * step, oz + np.arange(rows) * step)
    h0 = hm.astype(np.float32).copy()

    # protected ground: roads + trail + buildings, with a soft edge
    img = Image.new("L", (cols, rows), 0)
    d = ImageDraw.Draw(img)
    P = lambda x, z: ((x - ox) / step, (z - oz) / step)
    for r in roads:
        pts = [P(q[0], q[2]) for q in r["points"]]
        w = (r["width"] / 2 + r.get("sidewalk_width", 0.0) + PROTECT_ROAD) * 2 / step
        if len(pts) >= 2:
            d.line(pts, fill=255, width=max(1, int(round(w))), joint="curve")
        for p in pts:
            rr = w / 2
            d.ellipse([p[0] - rr, p[1] - rr, p[0] + rr, p[1] + rr], fill=255)
    for b in buildings:
        fp = [P(x, z) for x, z in b["footprint"]]
        d.polygon(fp, fill=255)
        d.line(fp + fp[:1], fill=255, width=max(1, int(round(PROTECT_BUILDING * 2 / step))))
    img = img.filter(ImageFilter.GaussianBlur(BLEND / step / 2))
    protect = np.clip(np.asarray(img, np.float32) / 255.0 * 1.6, 0, 1)

    dist = np.hypot(gx - peak[0], gz - peak[1])
    w = _smoothstep(LOW, HIGH, h0) * (1 - _smoothstep(RADIUS * 0.7, RADIUS, dist)) * (1 - protect)

    # the noise comes from a fixed square around the peak (not the whole grid): the rock keeps
    # its cliffs, gullies and scramble routes when the map grows (a bigger grid used to reshuffle
    # them all)
    N = int(np.ceil(2 * RADIUS / step)) + 8
    r0 = int(round((peak[1] - oz) / step)) - N // 2
    c0 = int(round((peak[0] - ox) / step)) - N // 2

    def fbm(cells):
        a = _fbm((N, N), cells, rng)
        out = np.full(hm.shape, 0.5, np.float32)
        rs, cs = max(r0, 0), max(c0, 0)
        re, ce = min(r0 + N, rows), min(c0 + N, cols)
        if re > rs and ce > cs:
            out[rs:re, cs:ce] = a[rs - r0:re - r0, cs - c0:ce - c0]
        return out

    # gullies and spurs (ridged noise, stretched downhill a little by mixing two scales)
    n = fbm([22, 11, 5])
    ridged = (1 - np.abs(2 * n - 1)) ** 2
    h1 = h0 + w * (ridged - 0.45) * 2 * NOISE_AMP

    # broken cliff bands: roughly along the contours, but wandering a lot, with varying
    # spacing and many gaps, so they read as outcrops rather than rings
    band = BAND * (0.7 + 0.6 * fbm([45, 20]))
    wob = (fbm([40, 16, 7]) - 0.5) * BAND * 2.6
    s = (h1 + wob) / band
    frac = s - np.floor(s)
    terr = (np.floor(s) + _smoothstep(RISER[0], RISER[1], frac)) * band - wob
    gaps = _smoothstep(0.42, 0.58, fbm([16, 8]))   # 0 = scramble route
    # plus a few routes that are always there (the random gaps alone may miss a whole side)
    bearing = np.arctan2(gz - peak[1], gx - peak[0])
    route = np.zeros(hm.shape, np.float32)
    for deg in ROUTES:
        da = bearing - np.radians(deg)
        lateral = dist * np.abs(np.sin(da))
        route = np.maximum(route, (np.cos(da) > 0) * _smoothstep(ROUTE_HALF + 4.0, ROUTE_HALF, lateral))
    gaps = gaps * (1 - route)
    k = w * gaps * 0.95
    h2 = h1 + (terr - h1) * k
    # crags: sharp small-scale ridges, strongest on the cliffs
    cliff = np.clip(np.hypot(*np.gradient(h2, step)) - 0.5, 0, 1)
    crag = (1 - np.abs(2 * fbm([4, 2]) - 1)) ** 3
    h2 = h2 + w * (1 - route) * (0.4 + cliff) * crag * 2.2

    hm[:, :] = h2.astype(np.float32)
    g = np.hypot(*np.gradient(hm, step))
    deg = np.degrees(np.arctan(g))
    zone = w > 0.5
    log(f"mountain: reshaped {zone.sum() * step * step / 1e4:.1f} ha around Morro Curral; "
        f"ground over 50° there: {np.mean(deg[zone] > 50) * 100:.0f}% "
        f"(before {np.mean(np.degrees(np.arctan(np.hypot(*np.gradient(h0, step))))[zone] > 50) * 100:.0f}%), "
        f"height {h0.max():.1f} -> {hm.max():.1f} m")
    # rock mask for the shader: the rugged zone (soft)
    rock = np.clip(_smoothstep(0.05, 0.5, w) * 0.85 + 0.15 * _smoothstep(0.0, 0.2, w), 0, 1)
    return rock.astype(np.float32)
