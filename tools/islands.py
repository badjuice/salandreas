"""The development islands south of town, for convert_maps.py (run last: it grows the heightmap).

Three islets joined to the ring road by a suspension bridge (and to each other by footbridges):
  - Gym:    movement metrics (jump gaps, ledge heights, slopes, crouch tunnels, ladders, pool)
  - Zoo:    every asset of the game laid out with labels and scale references
  - Museum: live exhibits of the game's systems with explanation boards
(see https://rystorm.com/blog/gyms-zoos-museums-your-documentation-should-be-in-game).
The Godot side (scripts/world/devspaces/) fills them; this module only shapes the ground:
flat plateaus with beaches around them, plus islands.json (outlines, plateaus, bridge ends).
"""
import math

import numpy as np

SEA_BED_DEPTH = 12.0
PLATEAU = 4.6                  # plateau height above sea level (above the beach sand)
PLATEAU_REL = 0.74             # plateau edge, as a fraction of the island radius
BEACH_REL = 0.9                # beach top
SEA_SLOPE = 34.0               # metres from the waterline to the deep sea bed
BRIDGE_LEN = 235.0             # ring road edge -> zoo island waterline (m)
MARGIN = 70.0                  # sea beyond the last island inside the heightmap
SEED = 5150

# name, kind, offset from the zoo island centre (x, z), radii (along x, along z)
ISLANDS = [
    ("Ilhéu do Ginásio", "gym", (-178.0, 22.0), (72.0, 58.0)),
    ("Ilhéu do Zoo", "zoo", (0.0, 0.0), (82.0, 64.0)),
    ("Ilhéu do Museu", "museum", (178.0, 22.0), (68.0, 56.0)),
]


def _smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def apply(hm, origin, step, coast, coast_mask, rock_mask, landmarks, log):
    rows, cols = hm.shape
    ox, oz = origin
    rng = np.random.default_rng(SEED)
    sea = coast["sea_level"]
    road_half = coast["road_half_width"]
    # --- bridge start: the lowest point of the south side of the ring road near the middle
    loop = np.array([q[:5] for q in coast["loop"]])        # x, z, H, nx, nz
    port_w = np.array([q[6] for q in coast["loop"]])
    mid_x = np.median(loop[:, 0])
    cand = np.where((loop[:, 4] > 0.85) & (np.abs(loop[:, 0] - mid_x) < 160) & (port_w < 0.01))[0]
    k = cand[np.argmin(loop[cand, 2] + np.abs(loop[cand, 0] - mid_x) * 0.01)]
    n = np.array([0.0, 1.0])
    start = loop[k, :2] + loop[k, 3:5] * (road_half + 0.5)
    start_h = float(loop[k, 2])
    # the shore: walk south from the road until the ground meets the sea
    def h_at(x, z, grid=None):
        g = hm if grid is None else grid
        c = np.clip((x - ox) / step, 0, g.shape[1] - 1.001)
        r = np.clip((z - oz) / step, 0, g.shape[0] - 1.001)
        c0, r0 = int(c), int(r)
        fc, fr = c - c0, r - r0
        return float(g[r0, c0] * (1 - fc) * (1 - fr) + g[r0, c0 + 1] * fc * (1 - fr)
                     + g[r0 + 1, c0] * (1 - fc) * fr + g[r0 + 1, c0 + 1] * fc * fr)
    zoo_r = dict((k_, r_) for _, k_, _, r_ in ISLANDS)["zoo"]
    zoo_c = start + n * (BRIDGE_LEN + zoo_r[1])

    # --- grow the heightmap southwards so the islands and some sea around them fit
    need_z = max(zoo_c[1] + off[1] + r[1] + SEA_SLOPE for _, _, off, r in ISLANDS) + MARGIN
    extra = max(0, int(math.ceil((need_z - (oz + (rows - 1) * step)) / step)))
    if extra:
        hm = np.vstack([hm, np.full((extra, cols), sea - SEA_BED_DEPTH, np.float32)])
        coast_mask = np.vstack([coast_mask, np.ones((extra, cols), np.float32)])
        rock_mask = np.vstack([rock_mask, np.zeros((extra, cols), np.float32)])
        rows += extra
    gx, gz = np.meshgrid(ox + np.arange(cols) * step, oz + np.arange(rows) * step)

    out = {"islands": [], "bridges": []}
    for name, kind, off, (rx, rz) in ISLANDS:
        c = zoo_c + np.array(off)
        dx, dz = (gx - c[0]) / rx, (gz - c[1]) / rz
        ang = np.arctan2(dz, dx)
        # irregular shoreline: a few low harmonics (the plateau itself stays a clean ellipse)
        wob = np.zeros_like(ang)
        for m, a in ((2, 0.05), (3, 0.06), (5, 0.04), (7, 0.025)):
            wob += a * np.sin(m * ang + rng.uniform(0, math.tau))
        rel = np.hypot(dx, dz)
        shore = 1.0 + wob
        rad_m = min(rx, rz)
        h = np.where(rel <= PLATEAU_REL, PLATEAU,
                     PLATEAU - (PLATEAU - 1.2) * _smoothstep(PLATEAU_REL, BEACH_REL * shore, rel))
        # beach down to the waterline, then the sea bed
        beach = 1.2 - 1.2 * _smoothstep(BEACH_REL * shore, shore, rel)
        h = np.where(rel < BEACH_REL * shore, h, beach)
        outside = (rel - shore) * rad_m
        seabed = sea - SEA_BED_DEPTH * _smoothstep(0, SEA_SLOPE, outside)
        h = np.where(rel <= shore, h, seabed)
        mask = rel < shore + SEA_SLOPE / rad_m + 0.05
        hm[mask] = np.maximum(hm[mask], h[mask].astype(np.float32))
        # outline at the waterline for the minimap
        th = np.linspace(0, math.tau, 96, endpoint=False)
        outline = []
        for t in th:
            lo, hi = 0.2, 1.6      # waterline along the ray (bisection on the heightmap)
            for _ in range(24):
                mid = (lo + hi) / 2
                p = c + np.array([math.cos(t) * rx, math.sin(t) * rz]) * mid
                if h_at(p[0], p[1]) > sea:
                    lo = mid
                else:
                    hi = mid
            p = c + np.array([math.cos(t) * rx, math.sin(t) * rz]) * lo
            outline.append([round(float(p[0]), 2), round(float(p[1]), 2)])
        out["islands"].append({"name": name, "kind": kind, "center": [round(float(c[0]), 2), round(float(c[1]), 2)],
                               "radii": [rx, rz], "plateau": PLATEAU + sea, "plateau_rel": PLATEAU_REL,
                               "outline": outline})
        landmarks.setdefault("places", []).append({"name": name, "type": "islet",
                                                   "pos": [round(float(c[0]), 2), round(float(c[1]), 2)]})

    def plateau_edge(isl, towards):
        c = np.array(isl["center"])
        d = np.array(towards) - c
        t = math.atan2(d[1] / isl["radii"][1], d[0] / isl["radii"][0])
        e = c + np.array([math.cos(t) * isl["radii"][0], math.sin(t) * isl["radii"][1]]) * (PLATEAU_REL - 0.03)
        return [round(float(e[0]), 2), round(float(e[1]), 2)]

    gym, zoo, museum = out["islands"]
    a = [round(float(start[0]), 2), round(float(start[1]), 2)]
    b = plateau_edge(zoo, start)
    out["bridges"].append({"name": "Ponte Suspensa", "kind": "suspension", "a": a + [round(start_h, 3)],
                           "b": b + [PLATEAU + sea], "width": 7.0})
    for other in (gym, museum):
        pa = plateau_edge(zoo, other["center"])
        pb = plateau_edge(other, zoo["center"])
        out["bridges"].append({"name": "Ponte do " + ("Ginásio" if other["kind"] == "gym" else "Museu"),
                               "kind": "foot", "a": pa + [PLATEAU + sea], "b": pb + [PLATEAU + sea], "width": 3.2})
    landmarks["places"].append({"name": "Ponte Suspensa", "type": "bridge",
                                "pos": [round((a[0] + b[0]) / 2, 2), round((a[1] + b[1]) / 2, 2)]})
    L = math.dist(a, b)
    log(f"islands: gym, zoo, museum south of town; suspension bridge {L:.0f} m from the ring road "
        f"(road height {start_h:.1f} m); heightmap grew by {extra * step:.0f} m to {rows}x{cols}")
    return hm, coast_mask, rock_mask, out
