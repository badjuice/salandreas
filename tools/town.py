"""Town details for convert_maps.py, run on the final building / road lists:

  - storeys: varied house heights like the real Espargos (mostly one- and two-storey
    concrete houses, some three/four-storey blocks in the centre), a recessed top floor on
    some houses, roof parapets of different heights, and roof clutter (water tanks,
    unfinished upper floors with rebar, stair huts)
  - alley walls: narrow gaps between houses of a continuous row are closed with a wall where
    they open onto the street, so the player can't slip behind the row
  - the summit road (the track up Morro Curral) gets a low stone wall on its downhill side

The OSM levels tag (building:levels) wins where it exists; landmark buildings (police,
hospital, church, the radio mast...) keep their height.
"""
import math

import numpy as np
from shapely.geometry import LineString, MultiLineString, Polygon
from shapely.ops import unary_union

SEED = 3112
STOREY = (2.85, 3.25)          # storey height range (m)
KEEP_KINDS = ("police", "hospital", "fire_station", "church", "tower", "tank", "stadium")
# storeys picked from the export's height class: {export storeys: [(storeys, weight)...]}
STOREY_MIX = {
    1: [(1, 0.70), (2, 0.30)],
    2: [(1, 0.32), (2, 0.48), (3, 0.20)],
    3: [(2, 0.30), (3, 0.50), (4, 0.20)],
    4: [(3, 0.35), (4, 0.45), (5, 0.20)],
}
SMALL_AREA = 45.0              # footprints smaller than this have at most 2 storeys
SETBACK_CHANCE = 0.30          # houses (2+ storeys) with a smaller top floor
SETBACK = (1.4, 2.6)           # top floor inset (m)
TANK_CHANCE = 0.35
REBAR_CHANCE = 0.22            # "unfinished" top: rebar sticking out of the corner columns
HUT_CHANCE = 0.15              # stair hut on the roof

ALLEY_MAX = 4.5                # gaps narrower than this between houses get walled
ALLEY_MIN_MOUTH = 0.6
ALLEY_MAX_MOUTH = 6.0
ALLEY_WALL_HEIGHT = 3.7        # too high to jump, vault or grab
ROAD_MARGIN = 0.8              # walls stay clear of roads and sidewalks by this much

SUMMIT_WALL_HEIGHT = 1.05
SUMMIT_WALL_OFFSET = 0.55      # beyond the road edge


def _poly(b):
    p = Polygon(b["footprint"])
    return p if p.is_valid else p.buffer(0)


def storeys(buildings, osm_levels, log):
    rng = np.random.default_rng(SEED)
    cents = np.array([np.mean(b["footprint"], axis=0) for b in buildings])
    centre = np.median(cents, axis=0)
    radius = np.percentile(np.linalg.norm(cents - centre, axis=1), 90)
    hist = {}
    for i, b in enumerate(buildings):
        if b.get("kind") in KEEP_KINDS or b.get("feature"):
            continue
        poly = _poly(b)
        area = poly.area
        lv = osm_levels.get(i)
        if lv:
            n = int(lv)
        else:
            base = int(np.clip(round(b["height"] / 3.0), 1, 4))
            # a little taller towards the town centre
            dc = np.linalg.norm(cents[i] - centre) / radius
            mix = list(STOREY_MIX[base])
            if dc < 0.45:
                mix = [(s, w * (1.0 + 0.35 * (s - 1))) for s, w in mix]
            s_, w_ = zip(*mix)
            w_ = np.array(w_) / sum(w_)
            n = int(rng.choice(s_, p=w_))
            if area < SMALL_AREA:
                n = min(n, 2)
            if area > 400 and n == 1:
                n = 2
        sh = float(rng.uniform(*STOREY))
        b["storeys"] = n
        b["height"] = round(n * sh, 2)
        b["parapet"] = round(float(rng.choice([0.25, 0.45, 0.7, 1.0], p=[0.3, 0.35, 0.2, 0.15])), 2)
        hist[n] = hist.get(n, 0) + 1
        # recessed top floor (a smaller room on the roof terrace)
        if n >= 2 and area > 60 and rng.random() < SETBACK_CHANCE:
            d = float(rng.uniform(*SETBACK))
            # shift the inset towards the back so the terrace faces the street
            inner = poly.buffer(-d, join_style=2)
            if not inner.is_empty and inner.geom_type == "Polygon" and inner.area > 0.35 * area:
                c = np.array(inner.exterior.coords)[:-1]
                if b.get("front"):
                    nx, nz = b["front"][2], b["front"][3]
                    c = c - np.array([nx, nz]) * d * 0.5
                    inner2 = Polygon(c)
                    if poly.contains(inner2):
                        c = np.array(inner2.exterior.coords)[:-1]
                if not Polygon(c).exterior.is_ccw:   # same winding as the footprints
                    c = c[::-1]
                b["upper"] = [[round(float(x), 3), round(float(z), 3)] for x, z in c]
                b["upper_height"] = round(sh, 2)
        # roof clutter
        roof = []
        inner = poly.buffer(-1.2)
        if not inner.is_empty and inner.area > 6:
            def spot():
                minx, miny, maxx, maxy = inner.bounds
                for _ in range(20):
                    x, z = rng.uniform(minx, maxx), rng.uniform(miny, maxy)
                    if inner.contains(Polygon([(x - .7, z - .7), (x + .7, z - .7), (x + .7, z + .7), (x - .7, z + .7)])):
                        return [round(x, 2), round(z, 2)]
                return None
            if rng.random() < TANK_CHANCE:
                p = spot()
                if p:
                    roof.append({"type": "tank", "pos": p, "size": round(float(rng.uniform(0.55, 0.8)), 2)})
            if rng.random() < HUT_CHANCE and "upper" not in b and area > 50:
                p = spot()
                if p:
                    roof.append({"type": "hut", "pos": p, "size": 2.2, "angle": round(float(rng.uniform(0, math.pi)), 3)})
            if rng.random() < REBAR_CHANCE:
                ring = np.array(poly.exterior.coords)[:-1]
                cen = np.array(poly.centroid.coords[0])
                pts = [list(np.round(q + (cen - q) / max(np.linalg.norm(cen - q), 1e-6) * 0.35, 2)) for q in ring]
                roof.append({"type": "rebar", "points": pts})
        if roof:
            b["roof"] = roof
    log("storeys: " + ", ".join(f"{k}: {v}" for k, v in sorted(hist.items()))
        + f"; recessed top floors {sum('upper' in b for b in buildings)}, "
          f"roof details {sum(len(b.get('roof', [])) for b in buildings)}")


def _road_buffers(roads):
    lines = []
    for r in roads:
        pts = [(p[0], p[2]) for p in r["points"]]
        if len(pts) >= 2:
            lines.append(LineString(pts).buffer(r["width"] / 2 + r.get("sidewalk_width", 0.0) + ROAD_MARGIN,
                                                cap_style=1))
    return unary_union(lines)


def alley_walls(buildings, roads, h_at, log):
    """Close narrow gaps between neighbouring houses where they open onto the street."""
    polys = [_poly(b) for b in buildings]
    U = unary_union(polys)
    r = ALLEY_MAX / 2
    closed = U.buffer(r, join_style=2, mitre_limit=2.0).buffer(-r, join_style=2, mitre_limit=2.0)
    gaps = closed.difference(U.buffer(0.02))
    road = _road_buffers(roads)
    walls = []
    geoms = [gaps] if gaps.geom_type == "Polygon" else list(getattr(gaps, "geoms", []))
    from shapely.strtree import STRtree
    tree = STRtree(polys)
    U_edge = U.buffer(0.12)
    for g in geoms:
        if g.geom_type != "Polygon" or g.area < 0.5:
            continue
        # must separate two different houses
        near = [i for i in tree.query(g.buffer(0.2)) if polys[i].distance(g) < 0.15]
        if len(near) < 2:
            continue
        if g.intersects(road):
            continue            # it's a street, not an alley
        mouths = g.exterior.difference(U_edge)
        segs = [mouths] if mouths.geom_type == "LineString" else list(getattr(mouths, "geoms", []))
        for s in segs:
            if s.geom_type != "LineString" or s.length < ALLEY_MIN_MOUTH or s.length > ALLEY_MAX_MOUTH:
                continue
            # extend a little into the houses so there's no crack
            c = np.array(s.coords)
            a, b = c[0], c[-1]
            d = (b - a) / max(np.linalg.norm(b - a), 1e-6)
            a, b = a - d * 0.25, b + d * 0.25
            mid = (a + b) / 2
            base = float(min(h_at(a[0], a[1]), h_at(b[0], b[1]), h_at(mid[0], mid[1])))
            walls.append({"type": "alley", "a": [round(float(a[0]), 3), round(float(a[1]), 3)],
                          "b": [round(float(b[0]), 3), round(float(b[1]), 3)],
                          "base": round(base, 3), "height": ALLEY_WALL_HEIGHT,
                          "door": bool((len(walls) * 7) % 5 == 0 and np.linalg.norm(b - a) > 1.6)})
    log(f"alley walls: {len(walls)} gaps closed between houses")
    return walls


def summit_wall(roads, peak, h_at, log):
    """Low stone wall along the downhill side of the track up Morro Curral."""
    best, best_d = None, 1e9
    for r in roads:
        if r.get("name") == "Avenida Marginal":
            continue
        P = np.array(r["points"])
        d = np.hypot(P[:, 0] - peak[0], P[:, 2] - peak[1]).min()
        rise = P[:, 1].max() - P[:, 1].min()
        if d < 80 and rise > 8 and d < best_d:
            best, best_d = r, d
    if best is None:
        log("summit wall: no road up the mountain found")
        return []
    P = np.array(best["points"])
    xz = P[:, [0, 2]]
    T = np.gradient(xz, axis=0)
    T /= np.maximum(np.linalg.norm(T, axis=1, keepdims=True), 1e-6)
    N = np.stack([-T[:, 1], T[:, 0]], axis=1)
    off = best["width"] / 2 + best.get("sidewalk_width", 0.0) + SUMMIT_WALL_OFFSET
    # downhill side: compare the ground a few metres out on each side, smoothed along the road
    probe = off + 3.0
    left = np.array([h_at(*(q + n * probe)) for q, n in zip(xz, N)])
    right = np.array([h_at(*(q - n * probe)) for q, n in zip(xz, N)])
    side = np.sign(np.convolve(right - left, np.ones(9) / 9, mode="same"))
    side[side == 0] = 1
    # one side for the whole road (switching sides looks odd); majority vote
    s = 1.0 if side.sum() >= 0 else -1.0
    line = xz + N * off * s
    # stop short of the summit buildings and the road's start
    # never on a road: at hairpins the offset line cuts across this road's other leg, and other
    # roads cross or run close; those points are dropped and the wall is split into pieces there
    line = line[2:-3]
    # every metre: a check at the vertices alone let a long segment cut across a road between
    # two clear ends
    seg = np.linalg.norm(np.diff(line, axis=0), axis=1)
    acc = np.concatenate([[0.0], np.cumsum(seg)])
    ts = np.arange(0.0, acc[-1], 1.0)
    line = np.stack([np.interp(ts, acc, line[:, 0]), np.interp(ts, acc, line[:, 1])], axis=1)
    ok = np.ones(len(line), bool)
    for r in roads:
        R_ = np.array(r["points"])[:, [0, 2]]
        if len(R_) < 2:
            continue
        # (the wall sits SUMMIT_WALL_OFFSET off its own road, so keep the margin under that)
        # other roads: room for the wall's thickness and a kerb beside it
        clear = r["width"] / 2 + r.get("sidewalk_width", 0.0) + (
            min(0.6, SUMMIT_WALL_OFFSET * 0.7) if r is best else 1.4)
        a_, b_ = R_[:-1], R_[1:]
        ab = b_ - a_
        t = np.clip(((line[:, None, :] - a_[None]) * ab[None]).sum(-1) / np.maximum((ab ** 2).sum(-1), 1e-9)[None], 0, 1)
        d = np.linalg.norm(line[:, None, :] - (a_[None] + t[..., None] * ab[None]), axis=-1).min(1)
        ok &= d >= clear
    walls, run = [], []
    for q, good in zip(line, ok):
        if good:
            run.append([round(float(q[0]), 3), round(float(q[1]), 3), round(float(h_at(*q)), 3)])
        else:
            if len(run) >= 3:
                walls.append(run)
            run = []
    if len(run) >= 3:
        walls.append(run)
    walls = [w[::3] + ([w[-1]] if (len(w) - 1) % 3 else []) for w in walls]
    log(f"summit wall: {sum(len(w) for w in walls)} points in {len(walls)} pieces along road {best['id']} "
        f"({'left' if s > 0 else 'right'} side), {int((~ok).sum())} points dropped off roads")
    return [{"type": "summit", "points": w, "height": SUMMIT_WALL_HEIGHT, "road": best["id"]} for w in walls]
