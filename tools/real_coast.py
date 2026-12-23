"""The real coast for convert_maps.py (replaces the invented oval coast and its ring road).

The core heightmap (2 m, the exported map) is grown to a rectangle on the island base's lattice
(tools/island_base.py) and:
  - ground no export covers takes the island base's heights (the Copernicus elevation model),
    eased onto the exports over BLEND metres so their edges show no step
  - land and sea follow the OpenStreetMap coastline: the sea bed falls away from it, the land
    just inside stays above the water
  - buildings, trees, landmarks and road stretches in the sea are dropped
  - the coast mask (1 = beach sand / sea bed, for the terrain shader) marks low coastal ground
Everything in Godot XZ on the converter's grid.
"""
import math

import numpy as np

import coast as _coast
import island_base

PAD = 300.0                    # sea / open ground round the exports' frame (m)
BLEND = 60.0                   # exports ease into the elevation model over this (m)...
BLEND_PER_M = 19.0             # ...plus this much per metre they disagree at their edge...
BLEND_MAX = 250.0              # ...up to this (the 30 m model rounds off cliffs the exports keep)
DETAIL_AMP = 0.12              # fine relief on the elevation model's ground (m)
BEACH_REACH = 90.0             # beach sand within this of the coast...
BEACH_TOP = 1.6                # ...on ground lower than this (m)
SEED = 20261223


def _smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def _push_pull(val, w):
    """Fills cells with w == 0 from the weighted ones nearby (pyramid push-pull)."""
    if min(val.shape) <= 2 or w.sum() == 0:
        return np.where(w > 0, val / np.maximum(w, 1e-9), (val.sum() / max(w.sum(), 1e-9)))
    r, c = val.shape
    R, C = -(-r // 2), -(-c // 2)
    pv = np.zeros((R * 2, C * 2), np.float64)
    pw = np.zeros((R * 2, C * 2), np.float64)
    pv[:r, :c] = val * w
    pw[:r, :c] = w
    sv = pv.reshape(R, 2, C, 2).sum((1, 3))
    sw = pw.reshape(R, 2, C, 2).sum((1, 3))
    coarse = _push_pull(np.where(sw > 0, sv / np.maximum(sw, 1e-9), 0.0), np.minimum(sw, 1.0))
    up = np.repeat(np.repeat(coarse, 2, 0), 2, 1)[:r, :c]
    return np.where(w > 0, val, up)


def core_rect(ox, oz, size_x, size_z, step):
    """The core's rectangle: the exports' frame grown by PAD, its size a whole number of base
    chunks (the base lattice goes through its north-west corner)."""
    q = island_base.BASE_CHUNK
    x0, z0 = ox - PAD, oz - PAD
    sx = math.ceil((size_x + 2 * PAD) / q) * q
    sz = math.ceil((size_z + 2 * PAD) / q) * q
    return x0, z0, x0 + sx, z0 + sz


def apply(hm_in, fake_in, ox, oz, step, base, rect, buildings, roads, trees, landmarks, green, log):
    x0, z0, x1, z1 = rect
    cols = int(round((x1 - x0) / step)) + 1
    rows = int(round((z1 - z0) / step)) + 1
    oc = int(round((ox - x0) / step))
    orr = int(round((oz - z0) / step))
    hm = np.zeros((rows, cols), np.float32)
    fake = np.ones((rows, cols), bool)
    r_in, c_in = hm_in.shape
    hm[orr:orr + r_in, oc:oc + c_in] = hm_in
    fake[orr:orr + r_in, oc:oc + c_in] = fake_in
    xs = x0 + np.arange(cols) * step

    # --- the elevation model under everything no export covers, eased onto the exports
    b = np.zeros((rows, cols), np.float32)
    for a in range(0, rows, 1024):
        e = min(rows, a + 1024)
        zs = z0 + np.arange(a, e) * step
        b[a:e] = island_base.sample(base, xs[None, :], zs[:, None])
    rng = np.random.default_rng(SEED)
    detail = np.zeros_like(b)
    for cell_m, w in ((24.0, 0.6), (10.0, 0.3), (4.0, 0.15)):
        detail += w * _coast.value_noise(b.shape, max(2, int(cell_m / step)), rng).astype(np.float32)
    b += detail * (DETAIL_AMP / 1.05)
    off = np.where(fake, 0.0, hm - b).astype(np.float32)
    real = ~fake
    if real.any():
        d_real = _coast.grid_distance(real, step, BLEND_MAX + step)
        k = 8                                  # the offset spread on a coarse grid (memory)
        R, C = -(-rows // k), -(-cols // k)
        pv = np.zeros((R * k, C * k), np.float32)
        pw = np.zeros((R * k, C * k), np.float32)
        near_edge = real & (_coast.grid_distance(fake, step, 3 * step) <= 2 * step)
        pv[:rows, :cols] = np.where(near_edge, off, 0)
        pw[:rows, :cols] = near_edge
        sv = pv.reshape(R, k, C, k).sum((1, 3))
        sw = pw.reshape(R, k, C, k).sum((1, 3))
        del pv, pw
        spread = _push_pull(np.where(sw > 0, sv / np.maximum(sw, 1e-9), 0.0), np.minimum(sw, 1.0))
        spread = np.repeat(np.repeat(spread, k, 0), k, 1)[:rows, :cols].astype(np.float32)
        reach = np.clip(BLEND + BLEND_PER_M * np.abs(spread), BLEND, BLEND_MAX)
        t = np.clip(d_real / reach, 0.0, 1.0)
        del reach
        del d_real
        fade = (1.0 - t * t * (3 - 2 * t)).astype(np.float32)
        del t
        hm = np.where(fake, b + spread * fade, hm).astype(np.float32)
        del spread, fade
        edge = off[near_edge]
        log(f"real coast: exports vs the elevation model at their edges: mean {edge.mean():+.2f} m, "
            f"RMS {np.sqrt((edge ** 2).mean()):.2f} m over {near_edge.sum()} cells")
        del near_edge
    else:
        hm = b.copy()
    del detail, off

    # --- land and sea from the coastline
    from PIL import Image, ImageDraw
    img = Image.new("L", (cols, rows), 0)
    dr = ImageDraw.Draw(img)
    for gp in base["polygons"]:
        dr.polygon([((x - x0) / step, (z - z0) / step) for x, z in gp], fill=255)
    land = np.asarray(img) > 127
    del img
    d_land = _coast.grid_distance(~land, step, 240.0)
    d_sea = _coast.grid_distance(land, step, 240.0)
    d_land = np.where(land, np.minimum(d_land, 240.0), 0.0).astype(np.float32)
    d_sea = np.where(land, 0.0, np.minimum(d_sea, 240.0)).astype(np.float32)
    ib = island_base
    sea_bed = -(ib.SHORE_DEPTH + np.minimum(ib.SHORE_SLOPE * d_sea, 3.0)
                + (ib.SHELF_DEPTH - 3.0) * (1.0 - np.exp(-d_sea / ib.SHELF_REACH)))
    # the sea comes from the island base (its bed has the relief, so the core meets it at its
    # edge); only near the shore, where 2 m matter, the bed follows this grid's own distance
    near = _smoothstep(40.0, 90.0, d_sea)
    hm = np.where(land, hm, np.minimum(b, sea_bed) * (1 - near) + b * near).astype(np.float32)
    del b, near
    lifted = np.maximum(hm, ib.LAND_MIN + ib.LAND_SLOPE * d_land)
    lift_w = np.clip(1.0 - (d_land - ib.LAND_LIFT_REACH * 0.5) / (ib.LAND_LIFT_REACH * 0.5), 0, 1)
    hm = np.where(land, hm + (lifted - hm) * lift_w, hm).astype(np.float32)
    del sea_bed, lifted, lift_w
    mask = np.where(land, np.clip(1.0 - d_land / BEACH_REACH, 0, 1) * np.clip((BEACH_TOP - hm) / 0.8, 0, 1), 1.0)
    mask = mask.astype(np.float32)
    log(f"real coast: core {cols}x{rows} at {step:.0f} m, land {land.sum() * step * step / 1e6:.2f} km², "
        f"sea {(~land).sum() * step * step / 1e6:.2f} km², heights {hm.min():.1f}..{hm.max():.1f} m")

    def is_land(x, z):
        c = np.clip(np.round((np.asarray(x) - x0) / step).astype(int), 0, cols - 1)
        r = np.clip(np.round((np.asarray(z) - z0) / step).astype(int), 0, rows - 1)
        return land[r, c]

    def h_at(x, z):
        c = np.clip((np.asarray(x) - x0) / step, 0, cols - 1.001)
        r = np.clip((np.asarray(z) - z0) / step, 0, rows - 1.001)
        c0, r0 = np.floor(c).astype(int), np.floor(r).astype(int)
        fc, fr = c - c0, r - r0
        return (hm[r0, c0] * (1 - fc) * (1 - fr) + hm[r0, c0 + 1] * fc * (1 - fr)
                + hm[r0 + 1, c0] * (1 - fc) * fr + hm[r0 + 1, c0 + 1] * fc * fr)

    # --- what stands in the sea goes
    kept = []
    for bd in buildings:
        fp = np.array(bd["footprint"], float)
        if is_land(fp[:, 0], fp[:, 1]).mean() >= 0.5:
            kept.append(bd)
    for i, bd in enumerate(kept):
        bd["id"] = i
    new_roads = []
    cut = 0
    for r in roads:
        pts = np.array(r["points"], float)
        on = is_land(pts[:, 0], pts[:, 2]) if len(pts) else np.zeros(0, bool)
        if on.all():
            new_roads.append(r)
            continue
        cut += 1
        run = []
        for p, o in list(zip(pts, on)) + [(None, False)]:
            if o:
                run.append(p)
                continue
            if len(run) >= 2 and np.linalg.norm(np.diff(np.array(run)[:, [0, 2]], axis=0), axis=1).sum() > 6.0:
                nr = dict(r)
                nr["points"] = [list(map(float, q)) for q in run]
                new_roads.append(nr)
            run = []
    for i, r in enumerate(new_roads):
        r["id"] = i
    new_trees = [t for t in trees if is_land(t["pos"][0], t["pos"][2])]
    new_green = [g for g in green if is_land(*np.mean(np.array(g), axis=0))]
    areas = [a for a in landmarks.get("areas", []) if is_land(*np.mean(np.array(a["polygon"], float), axis=0))]
    points = [p for p in landmarks.get("points", []) if is_land(p["pos"][0], p["pos"][1])]
    log(f"real coast: in the sea: {len(buildings) - len(kept)} buildings, {cut} roads cut, "
        f"{len(trees) - len(new_trees)} trees, {len(landmarks.get('areas', [])) - len(areas)} areas, "
        f"{len(landmarks.get('points', [])) - len(points)} points")
    landmarks["areas"] = areas
    landmarks["points"] = points
    # roads lie on the new ground (the made-up ground under them is the elevation model now)
    for r in new_roads:
        p = np.array(r["points"], float)
        p[:, 1] = h_at(p[:, 0], p[:, 2])
        r["points"] = [[round(float(a), 3), round(float(b_), 3), round(float(c), 3)] for a, b_, c in p]
    for t in new_trees:
        t["pos"][1] = round(float(h_at(t["pos"][0], t["pos"][2])), 3)
    outline = []
    for gp in base["polygons"]:
        from shapely.geometry import Polygon
        sp = Polygon(gp).simplify(4.0)
        if sp.area < 2000.0:
            continue
        outline.append([[round(float(x), 1), round(float(z), 1)] for x, z in np.asarray(sp.exterior.coords)[:-1]])
    coast = {"sea_level": 0.0, "road_name": "", "road_half_width": 0.0, "loop": [], "palms": [], "port": None,
             "outline": outline}
    return hm, (x0, z0), ((cols - 1) * step, (rows - 1) * step), kept, new_roads, new_trees, new_green, coast, mask, land
