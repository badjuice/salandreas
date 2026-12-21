"""The development islands south of town, for convert_maps.py (run last: it grows the heightmap).

Three islets joined to the ring road by a suspension bridge (and to each other by footbridges),
plus two with no bridge: Ilhéu da Palmeira (a sandbank) and the shooting range (teleport pads):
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
    ("Ilhéu do Ginásio", "gym", (-430.0, 70.0), (92.0, 72.0)),
    ("Ilhéu do Zoo", "zoo", (0.0, 0.0), (102.0, 80.0)),
    ("Ilhéu do Museu", "museum", (415.0, 135.0), (88.0, 70.0)),
    # no bridge: a sandbank with palms, a lawn chair and a cocktail, swim or drive a quad over
    ("Ilhéu da Palmeira", "palm", (-185.0, 205.0), (24.0, 19.0)),
    # no bridge either: the shooting range, reached by the teleport pads (long, for the lanes)
    ("Ilhéu da Carreira de Tiro", "range", (175.0, 390.0), (96.0, 58.0)),
]
PALM_PLATEAU = 1.5             # the palm islet is a low sandbank
# shoreline: harmonics (order, amplitude) plus one headland or spit per island, so no two
# islets look alike; the plateau edge only ever grows outwards from the clean ellipse (the
# builders rely on its inscribed square)
SHORE_HARMONICS = ((2, 0.13), (3, 0.14), (4, 0.09), (5, 0.08), (6, 0.05), (7, 0.06), (9, 0.045), (11, 0.03), (13, 0.025))
HEADLAND = (0.45, 0.55)        # extra reach (× radius) and angular width (rad) of the headland
COVE = (0.22, 0.4)             # a bay cut into the beach on another side (depth × radius, width)
SHORE_MIN = 0.92               # never closer to the centre than this (keeps the beach)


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
    need_z = max(zoo_c[1] + off[1] + r[1] * (1.0 + HEADLAND[0] + 0.3) + SEA_SLOPE for _, _, off, r in ISLANDS) + MARGIN
    extra = max(0, int(math.ceil((need_z - (oz + (rows - 1) * step)) / step)))
    if extra:
        hm = np.vstack([hm, np.full((extra, cols), sea - SEA_BED_DEPTH, np.float32)])
        coast_mask = np.vstack([coast_mask, np.ones((extra, cols), np.float32)])
        rock_mask = np.vstack([rock_mask, np.zeros((extra, cols), np.float32)])
        rows += extra
    xs = ox + np.arange(cols) * step
    zs = oz + np.arange(rows) * step

    out = {"islands": [], "bridges": []}
    for name, kind, off, (rx, rz) in ISLANDS:
        c = zoo_c + np.array(off)
        # only the square the islet and its slope down to the sea bed can reach (the whole grid
        # held a dozen full-size float64 arrays per islet on the 10 km map)
        reach = max(rx, rz) * (1.0 + sum(abs(a) for _, a in SHORE_HARMONICS) + HEADLAND[0] + 0.1) \
            + SEA_SLOPE * max(rx, rz) / min(rx, rz) + 4 * step
        cs_, ce_ = np.searchsorted(xs, c[0] - reach), np.searchsorted(xs, c[0] + reach, side="right")
        rs_, re_ = np.searchsorted(zs, c[1] - reach), np.searchsorted(zs, c[1] + reach, side="right")
        gx, gz = np.meshgrid(xs[cs_:ce_], zs[rs_:re_])
        hmw = hm[rs_:re_, cs_:ce_]          # a view: the islet is written straight into hm
        dx, dz = (gx - c[0]) / rx, (gz - c[1]) / rz
        ang = np.arctan2(dz, dx)
        # bridges land towards the zoo (and the town for the zoo): keep the headland away
        if kind == "zoo":
            to_bridges = [math.atan2(-1.0, 0.0)] + [math.atan2(o[1] / rz, o[0] / rx) for _, k_, o, _ in ISLANDS if k_ in ("gym", "museum")]
        elif kind in ("palm", "range"):
            to_bridges = []
        else:
            # to the zoo and north to the ring road (its own bridge to town)
            to_bridges = [math.atan2((zoo_c[1] - c[1]) / rz, (zoo_c[0] - c[0]) / rx), math.atan2(-1.0, 0.0)]
        for _ in range(50):
            head_at = rng.uniform(-math.pi, math.pi)
            if all(abs((head_at - b + math.pi) % math.tau - math.pi) > 1.1 for b in to_bridges):
                break

        for _ in range(50):
            cove_at = rng.uniform(-math.pi, math.pi)
            if abs((cove_at - head_at + math.pi) % math.tau - math.pi) > 1.4 and \
                    all(abs((cove_at - b + math.pi) % math.tau - math.pi) > 1.0 for b in to_bridges):
                break

        def shore_of(a):
            w = np.zeros_like(a)
            for m, amp in SHORE_HARMONICS:
                w += amp * np.sin(m * a + phases[m])
            da = (a - head_at + np.pi) % (2 * np.pi) - np.pi
            w += HEADLAND[0] * np.exp(-(da / HEADLAND[1]) ** 2)
            dc = (a - cove_at + np.pi) % (2 * np.pi) - np.pi
            w -= COVE[0] * np.exp(-(dc / COVE[1]) ** 2)
            # the bridge landings stay close to the plain ellipse
            for b in to_bridges:
                db = (a - b + np.pi) % (2 * np.pi) - np.pi
                w *= 1.0 - 0.8 * np.exp(-(db / 0.35) ** 2)
            return np.maximum(1.0 + w, SHORE_MIN if kind != "palm" else 0.75)
        phases = {m: rng.uniform(0, math.tau) for m, _ in SHORE_HARMONICS}
        rel = np.hypot(dx, dz)
        shore = shore_of(ang)
        plateau_edge_rel = PLATEAU_REL * (1.0 + np.maximum(0.0, (shore - 1.0) * 0.7))
        rad_m = min(rx, rz)
        top = PLATEAU if kind != "palm" else PALM_PLATEAU
        if kind == "palm":
            # a sandbank: a low dome of sand with a few ripples, all beach
            h = top * (1.0 - _smoothstep(0.0, shore, rel) ** 1.6) + 0.12 * np.sin(gx * 0.35) * np.sin(gz * 0.29)
            h = np.maximum(h, 0.0)
        else:
            h = np.where(rel <= plateau_edge_rel, top,
                         top - (top - 1.2) * _smoothstep(plateau_edge_rel, BEACH_REL * shore, rel))
            # beach down to the waterline, then the sea bed
            beach = 1.2 - 1.2 * _smoothstep(BEACH_REL * shore, shore, rel)
            h = np.where(rel < BEACH_REL * shore, h, beach)
        outside = (rel - shore) * rad_m
        seabed = sea - (SEA_BED_DEPTH if kind != "palm" else 5.0) * _smoothstep(0, SEA_SLOPE, outside)
        h = np.where(rel <= shore, h, seabed)
        mask = rel < shore + SEA_SLOPE / rad_m + 0.05
        # the window must hold all of it (unless it stops at the grid's own edge)
        if (mask[0].any() and rs_ > 0) or (mask[-1].any() and re_ < rows) or \
                (mask[:, 0].any() and cs_ > 0) or (mask[:, -1].any() and ce_ < cols):
            raise RuntimeError(f"islands: {name} reaches past its window ({reach:.0f} m)")
        hmw[mask] = np.maximum(hmw[mask], h[mask].astype(np.float32))
        # outline at the waterline for the minimap
        th = np.linspace(0, math.tau, 96, endpoint=False)
        outline = []
        for t in th:
            lo, hi = 0.2, 2.2      # waterline along the ray (bisection on the heightmap)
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
                               "radii": [rx, rz], "plateau": top + sea, "plateau_rel": PLATEAU_REL,
                               "outline": outline})
        landmarks.setdefault("places", []).append({"name": name, "type": "islet",
                                                   "pos": [round(float(c[0]), 2), round(float(c[1]), 2)]})

    def plateau_edge(isl, towards):
        c = np.array(isl["center"])
        d = np.array(towards) - c
        t = math.atan2(d[1] / isl["radii"][1], d[0] / isl["radii"][0])
        e = c + np.array([math.cos(t) * isl["radii"][0], math.sin(t) * isl["radii"][1]]) * (PLATEAU_REL - 0.03)
        return [round(float(e[0]), 2), round(float(e[1]), 2)]

    gym, zoo, museum = out["islands"][:3]
    a = [round(float(start[0]), 2), round(float(start[1]), 2)]
    b = plateau_edge(zoo, start)
    out["bridges"].append({"name": "Ponte Suspensa", "kind": "suspension", "a": a + [round(start_h, 3)],
                           "b": b + [PLATEAU + sea], "width": 7.0})
    for other in (gym, museum):
        pa = plateau_edge(zoo, other["center"])
        pb = plateau_edge(other, zoo["center"])
        out["bridges"].append({"name": "Ponte do " + ("Ginásio" if other["kind"] == "gym" else "Museu"),
                               "kind": "foot", "a": pa + [PLATEAU + sea], "b": pb + [PLATEAU + sea], "width": 3.2})
    # each outer islet also gets its own bridge to the ring road: from the nearest low point
    # of the south side of the road
    for other, bname in ((gym, "Ponte do Oeste"), (museum, "Ponte do Leste")):
        oc = np.array(other["center"])
        best, best_cost = None, 1e18
        for q in range(len(loop)):
            if loop[q, 4] < 0.5 or port_w[q] > 0.01:
                continue
            p0 = loop[q, :2] + loop[q, 3:5] * (road_half + 0.5)
            d = math.dist(p0, oc)
            # keep clear of the main bridge's landing
            if math.dist(p0, start) < 120.0:
                continue
            cost = d + float(loop[q, 2]) * 4.0
            if cost < best_cost:
                best_cost, best = cost, (p0, float(loop[q, 2]))
        if best is None:
            continue
        p0, ph = best
        pa = [round(float(p0[0]), 2), round(float(p0[1]), 2)]
        pb = plateau_edge(other, p0)
        out["bridges"].append({"name": bname, "kind": "suspension", "a": pa + [round(ph, 3)],
                               "b": pb + [PLATEAU + sea], "width": 7.0})
        landmarks["places"].append({"name": bname, "type": "bridge",
                                    "pos": [round((pa[0] + pb[0]) / 2, 2), round((pa[1] + pb[1]) / 2, 2)]})
        log(f"islands: {bname} {math.dist(pa, pb):.0f} m to the {other['kind']} islet")
    landmarks["places"].append({"name": "Ponte Suspensa", "type": "bridge",
                                "pos": [round((a[0] + b[0]) / 2, 2), round((a[1] + b[1]) / 2, 2)]})
    L = math.dist(a, b)
    log(f"islands: gym, zoo, museum south of town; suspension bridge {L:.0f} m from the ring road "
        f"(road height {start_h:.1f} m); heightmap grew by {extra * step:.0f} m to {rows}x{cols}")
    return hm, coast_mask, rock_mask, out
