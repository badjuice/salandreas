"""The development islands, for convert_maps.py: one off each tip of the island (N, S, E, W).

Three islets each joined to the shore by a suspension bridge, plus two with no bridge: Ilhéu da
Palmeira (a sandbank beside the zoo) and the shooting range (teleport pads):
  - Gym:    movement metrics (jump gaps, ledge heights, slopes, crouch tunnels, ladders, pool)
  - Zoo:    every asset of the game laid out with labels and scale references
  - Museum: live exhibits of the game's systems with explanation boards
(see https://rystorm.com/blog/gyms-zoos-museums-your-documentation-should-be-in-game).
The Godot side (scripts/world/devspaces/) fills them; this module only shapes the ground:
flat plateaus with beaches around them, plus islands.json (outlines, plateaus, bridge ends) and
a 2 m heightmap patch for each (the island base round them is 8 m).
"""
import math

import numpy as np

SEA_BED_DEPTH = 12.0
PLATEAU = 4.6                  # plateau height above sea level (above the beach sand)
PLATEAU_REL = 0.74             # plateau edge, as a fraction of the island radius
BEACH_REL = 0.9                # beach top
SEA_SLOPE = 34.0               # metres from the waterline to the deep sea bed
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


# where each islet goes: one off each tip of the island (the user, 22 Dec 2026: for now; later
# they move inside the island); the palm sandbank keeps the zoo company
TIPS = {"gym": "N", "zoo": "S", "museum": "E", "range": "W"}
PALM_OFFSET = (-185.0, 205.0)  # from the zoo's centre, turned with the zoo's tip
SHORE_GAP = 230.0              # open water between the island's shore and an islet's waterline (m)
LAND_CLEAR = 160.0             # ...and at least this much to any other land
BRIDGE_LANDING = 2.5           # a bridge starts where the shore ground is this high (m)
PATCH_STEP = 2.0               # the islets' own heightmaps (detail patches) are on this grid


def _shape(kind, c, rx, rz, gx, gz, rng, to_bridges, sea):
    """Heights of one islet on the grid points gx, gz and the mask of where it is written."""
    dx, dz = (gx - c[0]) / rx, (gz - c[1]) / rz
    ang = np.arctan2(dz, dx)
    for _ in range(50):
        head_at = rng.uniform(-math.pi, math.pi)
        if all(abs((head_at - b + math.pi) % math.tau - math.pi) > 1.1 for b in to_bridges):
            break
    for _ in range(50):
        cove_at = rng.uniform(-math.pi, math.pi)
        if abs((cove_at - head_at + math.pi) % math.tau - math.pi) > 1.4 and \
                all(abs((cove_at - b + math.pi) % math.tau - math.pi) > 1.0 for b in to_bridges):
            break
    phases = {m: rng.uniform(0, math.tau) for m, _ in SHORE_HARMONICS}

    def shore_of(a):
        w = np.zeros_like(a)
        for m, amp in SHORE_HARMONICS:
            w += amp * np.sin(m * a + phases[m])
        da = (a - head_at + np.pi) % (2 * np.pi) - np.pi
        w += HEADLAND[0] * np.exp(-(da / HEADLAND[1]) ** 2)
        dc = (a - cove_at + np.pi) % (2 * np.pi) - np.pi
        w -= COVE[0] * np.exp(-(dc / COVE[1]) ** 2)
        for b in to_bridges:              # the bridge landings stay close to the plain ellipse
            db = (a - b + np.pi) % (2 * np.pi) - np.pi
            w *= 1.0 - 0.8 * np.exp(-(db / 0.35) ** 2)
        return np.maximum(1.0 + w, SHORE_MIN if kind != "palm" else 0.75)
    rel = np.hypot(dx, dz)
    shore = shore_of(ang)
    plateau_edge_rel = PLATEAU_REL * (1.0 + np.maximum(0.0, (shore - 1.0) * 0.7))
    rad_m = min(rx, rz)
    top = PLATEAU if kind != "palm" else PALM_PLATEAU
    if kind == "palm":
        h = top * (1.0 - _smoothstep(0.0, shore, rel) ** 1.6) + 0.12 * np.sin(gx * 0.35) * np.sin(gz * 0.29)
        h = np.maximum(h, 0.0)
    else:
        h = np.where(rel <= plateau_edge_rel, top,
                     top - (top - 1.2) * _smoothstep(plateau_edge_rel, BEACH_REL * shore, rel))
        beach = 1.2 - 1.2 * _smoothstep(BEACH_REL * shore, shore, rel)
        h = np.where(rel < BEACH_REL * shore, h, beach)
    outside = (rel - shore) * rad_m
    seabed = sea - (SEA_BED_DEPTH if kind != "palm" else 5.0) * _smoothstep(0, SEA_SLOPE, outside)
    h = np.where(rel <= shore, h, seabed)
    mask = rel < shore + SEA_SLOPE / rad_m + 0.05
    return h, mask, top


def _reach(rx, rz):
    return max(rx, rz) * (1.0 + sum(abs(a) for _, a in SHORE_HARMONICS) + HEADLAND[0] + 0.1) \
        + SEA_SLOPE * max(rx, rz) / min(rx, rz) + 8.0


def apply(base, landmarks, log, sea=0.0):
    """Places the islets off the island's tips. Writes them into the island base (8 m) and returns
    (islands.json data, patches): each patch a 2 m heightmap {name, origin, cols, rows, step,
    heights} on the base lattice (the base terrain is not built under it)."""
    import island_base as ib
    from shapely.geometry import Point, Polygon
    rng = np.random.default_rng(SEED)
    polys = [Polygon(p) for p in base["polygons"]]
    main = polys[0]
    P = np.asarray(main.exterior.coords)
    tips = {"N": (P[P[:, 1].argmin()], np.array([0.0, -1.0])), "S": (P[P[:, 1].argmax()], np.array([0.0, 1.0])),
            "E": (P[P[:, 0].argmax()], np.array([1.0, 0.0])), "W": (P[P[:, 0].argmin()], np.array([-1.0, 0.0]))}
    spec = {k: (name, off, r) for name, k, off, r in ISLANDS}
    bh = base["heights"]
    box, boz = base["origin"]
    bs = base["step"]
    q = ib.BASE_CHUNK
    out = {"islands": [], "bridges": []}
    patches = []
    groups = []
    for kind, tip in TIPS.items():
        name, _off, (rx, rz) = spec[kind]
        t, d = tips[tip]
        along = abs(d[0]) * rx + abs(d[1]) * rz
        c = t + d * (SHORE_GAP + along)
        for _ in range(40):              # clear of every other bit of land
            if all(pl.distance(Point(*c)) > LAND_CLEAR + max(rx, rz) for pl in polys):
                break
            c = c + d * 25.0
        members = [(name, kind, c, (rx, rz))]
        if kind == "zoo":
            pname, _, prr = spec["palm"]
            side = np.array([-d[1], d[0]])
            members.append((pname, "palm", c + side * PALM_OFFSET[0] + d * PALM_OFFSET[1], prr))
        groups.append((kind, t, d, members))

    for kind, tip_pt, d, members in groups:
        # the patch: every member's reach, on the base lattice
        lo = np.min([m[2] - _reach(*m[3]) for m in members], axis=0)
        hi = np.max([m[2] + _reach(*m[3]) for m in members], axis=0)
        px0 = box + math.floor((lo[0] - box) / q) * q
        pz0 = boz + math.floor((lo[1] - boz) / q) * q
        px1 = box + math.ceil((hi[0] - box) / q) * q
        pz1 = boz + math.ceil((hi[1] - boz) / q) * q
        pc, pr = int(round((px1 - px0) / PATCH_STEP)) + 1, int(round((pz1 - pz0) / PATCH_STEP)) + 1
        xs = px0 + np.arange(pc) * PATCH_STEP
        zs = pz0 + np.arange(pr) * PATCH_STEP
        gx, gz = np.meshgrid(xs, zs)
        ph = ib.sample(base, gx, gz).astype(np.float32)
        # the base's own grid points inside the patch (the islets drawn there too, coarser)
        bc0, bc1 = int(round((px0 - box) / bs)), int(round((px1 - box) / bs))
        br0, br1 = int(round((pz0 - boz) / bs)), int(round((pz1 - boz) / bs))
        bgx, bgz = np.meshgrid(box + np.arange(bc0, bc1 + 1) * bs, boz + np.arange(br0, br1 + 1) * bs)
        bview = bh[br0:br1 + 1, bc0:bc1 + 1]
        land_pt = None
        if kind in ("gym", "zoo", "museum"):
            # the bridge comes from the nearest shore point, a little inland where the ground is up
            c = members[0][2]
            near = np.asarray(polys[0].exterior.interpolate(polys[0].exterior.project(Point(*c))).coords)[0]
            inward = (near - c) / max(np.linalg.norm(near - c), 1e-6)
            # a flat sandy tip (the south): further inland, then lower ground will do
            land_pt = None
            for need, reach in ((BRIDGE_LANDING, 200.0), (1.5, 450.0), (0.9, 700.0)):
                p_ = near.copy()
                for _ in range(int(reach / 2.0)):
                    if float(ib.sample(base, np.array([p_[0]]), np.array([p_[1]]))[0]) >= need:
                        land_pt = p_
                        break
                    p_ = p_ + inward * 2.0
                if land_pt is not None:
                    break
            if land_pt is None:
                land_pt = near + inward * 60.0
        for name, k, c, (rx, rz) in members:
            to_bridges = []
            if land_pt is not None and k == kind:
                to_bridges = [math.atan2((land_pt[1] - c[1]) / rz, (land_pt[0] - c[0]) / rx)]
            seed = int(rng.integers(1 << 30))
            h, m, top = _shape(k, c, rx, rz, gx, gz, np.random.default_rng(seed), to_bridges, sea)
            ph[m] = np.maximum(ph[m], h[m].astype(np.float32))
            hb, mb, _ = _shape(k, c, rx, rz, bgx, bgz, np.random.default_rng(seed), to_bridges, sea)
            bview[mb] = np.maximum(bview[mb], hb[mb].astype(np.float32))
            base["land"][br0:br1 + 1, bc0:bc1 + 1] |= mb & (hb > sea)
            base["ocean"][br0:br1 + 1, bc0:bc1 + 1] &= ~(mb & (hb > sea))

            def h_patch(x, z):
                cc = np.clip((x - px0) / PATCH_STEP, 0, pc - 1.001)
                rr = np.clip((z - pz0) / PATCH_STEP, 0, pr - 1.001)
                c0, r0 = int(cc), int(rr)
                fc, fr = cc - c0, rr - r0
                return float(ph[r0, c0] * (1 - fc) * (1 - fr) + ph[r0, c0 + 1] * fc * (1 - fr)
                             + ph[r0 + 1, c0] * (1 - fc) * fr + ph[r0 + 1, c0 + 1] * fc * fr)
            outline = []
            for t_ in np.linspace(0, math.tau, 96, endpoint=False):
                lo_, hi_ = 0.2, 2.2
                for _ in range(24):
                    mid = (lo_ + hi_) / 2
                    p = c + np.array([math.cos(t_) * rx, math.sin(t_) * rz]) * mid
                    if h_patch(p[0], p[1]) > sea:
                        lo_ = mid
                    else:
                        hi_ = mid
                p = c + np.array([math.cos(t_) * rx, math.sin(t_) * rz]) * lo_
                outline.append([round(float(p[0]), 2), round(float(p[1]), 2)])
            out["islands"].append({"name": name, "kind": k, "center": [round(float(c[0]), 2), round(float(c[1]), 2)],
                                   "radii": [rx, rz], "plateau": top + sea, "plateau_rel": PLATEAU_REL,
                                   "outline": outline})
            landmarks.setdefault("places", []).append({"name": name, "type": "islet",
                                                       "pos": [round(float(c[0]), 2), round(float(c[1]), 2)]})
        if land_pt is not None:
            isl = next(i for i in out["islands"] if i["kind"] == kind)
            c = np.array(isl["center"])
            dd = land_pt - c
            tt = math.atan2(dd[1] / isl["radii"][1], dd[0] / isl["radii"][0])
            e = c + np.array([math.cos(tt) * isl["radii"][0], math.sin(tt) * isl["radii"][1]]) * (PLATEAU_REL - 0.03)
            ah = float(ib.sample(base, np.array([land_pt[0]]), np.array([land_pt[1]]))[0])
            bname = {"gym": "Ponte do Ginásio", "zoo": "Ponte do Zoo", "museum": "Ponte do Museu"}[kind]
            a = [round(float(land_pt[0]), 2), round(float(land_pt[1]), 2), round(ah, 3)]
            b = [round(float(e[0]), 2), round(float(e[1]), 2), PLATEAU + sea]
            out["bridges"].append({"name": bname, "kind": "suspension", "a": a, "b": b, "width": 7.0})
            landmarks["places"].append({"name": bname, "type": "bridge",
                                        "pos": [round((a[0] + b[0]) / 2, 2), round((a[1] + b[1]) / 2, 2)]})
            log(f"islands: {members[0][0]} off the {TIPS[kind]} tip, bridge {math.dist(a[:2], b[:2]):.0f} m "
                f"from the shore ({ah:.1f} m up)")
        else:
            log(f"islands: {members[0][0]} off the {TIPS[kind]} tip (no bridge)")
        patches.append({"name": kind, "origin": [float(px0), float(pz0)], "cols": pc, "rows": pr,
                        "step": PATCH_STEP, "heights": ph})
    return out, patches
