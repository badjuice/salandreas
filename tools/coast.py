"""The invented coast of v0.6 to v0.24 (no longer run: tools/real_coast.py follows the real
OpenStreetMap coastline since v0.25). Its helpers stay in use: value_noise, grid_distance.

What apply() did: coastline, beaches, ring road and port for convert_maps.py.

Turns the square map into an island-like town:
  - a closed ring road ("Avenida Marginal") runs ~40 m inside the old square edge, on a gently
    wobbling line with limited grade
  - seaward of it the terrain drops to the sea: wide beaches where the road is low (east, south),
    short embankments / cliffs where it is high (Morro Curral, west)
  - inland the terrain blends back into the original heights
  - a small fishing port replaces the beach at the lowest point of the east coast
  - buildings, roads, trees and landmarks that end up in the sea, on the ring road or on ground
    that had to be reshaped are removed; roads crossing the ring road are cut to meet it

Everything works in Godot XZ (x east, z south) on the converter's heightmap grid.
Outputs (returned to convert_maps.py): new heightmap (in place), filtered lists, the ring road
(added to roads), coast.json data and a mask of the beach / sea bed for the terrain shader.
"""
import math

import numpy as np

SEA_LEVEL = 0.0
ROAD_NAME = "Avenida Marginal"
ROAD_WIDTH = 10.0
SHOULDER = 1.5
LOOP_INSET = 32.0              # ring road centre, metres inside the square edge (average): the
                               # wobble pushes headlands out over made-up ground and bays inland
# (amplitude m, waves per loop): big bays and headlands down to small kinks, so the coast never
# reads as a straight line (the user wants irregular, natural shapes)
LOOP_WOBBLE = ((60.0, 2), (46.0, 3), (34.0, 4), (30.0, 5), (22.0, 7), (18.0, 9), (12.0, 13), (8.0, 17),
               (6.0, 21), (4.0, 29), (2.5, 34))
LOOP_NOISE = 14.0              # plus a smoothed random walk (m), so the bends are not regular
SUPERELLIPSE_N = 3.0           # corner roundness of the loop (higher = squarer)
LOOP_STEP = 4.0                # ring road vertex spacing (m)
SMOOTH_WINDOW = 120.0          # ring road height smoothing along the loop (m)
MAX_GRADE = 0.09               # ring road max slope
ROAD_MIN_HEIGHT = SEA_LEVEL + 1.9
BEACH_TOP = SEA_LEVEL + 1.4    # where the sand starts (top of the beach)
PAD = 240.0                    # the heightmap is extended by this much on every side (sea bed)
RELIEF_AMP = 7.0               # made-up hills and dips where there is no real data (m)
RELIEF_RAMP = 60.0             # they fade in over this distance from the real data (m)
MIN_SEA_GAP = 50.0             # coastline stays this far inside the extended heightmap
SEA_BED_DEPTH = 12.0           # sea bed depth far out (the water shader assumes this off the map)
VILLAGE_REACH = 450.0          # buildings this close to an OSM village point are kept off the sea...
VILLAGE_BULGE = 380.0          # m: half-width of the loop's bulge round a village
VILLAGE_FROM_TOWN = 1500.0     # ...for villages at least this far from the town's place point
MAX_REMOVED_SHARE = 0.15       # more buildings than this lost to the coast = a broken loop: stop
COAST_BAND_ROWS = 256          # the new heightmap is worked out this many rows at a time
PROTECT_GAP = 12.0             # protected buildings keep this much room from the road edge
PORT_HALF = 32.0               # port length along the coast = 2 * PORT_HALF
PORT_BLEND = 14.0
PORT_APRON = 18.0              # boat yard / quay depth from the road edge
PORT_DEPTH = 2.8               # water depth at the quay
PORT_CUT = 3.0                 # the ground drops to the port floor this far behind the quay edge
BUILDING_MAX_CHANGE = 1.5      # remove buildings whose ground moved more than this (m)
SEED = 20261203


def _smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def _resample_closed(pts, step):
    p = np.vstack([pts, pts[:1]])
    seg = np.linalg.norm(np.diff(p, axis=0), axis=1)
    s = np.concatenate([[0], np.cumsum(seg)])
    n = max(16, int(round(s[-1] / step)))
    t = np.linspace(0, s[-1], n, endpoint=False)
    return np.stack([np.interp(t, s, p[:, 0]), np.interp(t, s, p[:, 1])], axis=1)


def _soft_clip(P, lo, hi, knee=40.0):
    """Keeps points inside [lo, hi] without the straight runs a hard clip makes: within `knee`
    of a limit the overshoot is squashed smoothly, so the wobble still shows."""
    out = P.copy()
    for ax in (0, 1):
        v = out[:, ax]
        top = hi[ax] - knee
        over = v > top
        v[over] = top + knee * np.tanh((v[over] - top) / knee)
        bot = lo[ax] + knee
        under = v < bot
        v[under] = bot - knee * np.tanh((bot - v[under]) / knee)
        out[:, ax] = v
    return out


def _loop_frames(P, centre):
    T = np.roll(P, -1, axis=0) - np.roll(P, 1, axis=0)
    T /= np.linalg.norm(T, axis=1, keepdims=True)
    N = np.stack([T[:, 1], -T[:, 0]], axis=1)
    if np.mean(np.sum(N * (P - centre), axis=1)) < 0:
        N = -N
    return T, N


def _circular_smooth(v, win):
    win = max(1, int(win)) | 1
    k = np.ones(win) / win
    pad = win // 2
    return np.convolve(np.concatenate([v[-pad:], v, v[:pad]]), k, mode="valid")


def _along(i, j, n, step):
    d = abs(i - j) % n
    return min(d, n - d) * step


def _smooth_path(pc, max_turn_deg=75.0, iters=3):
    """Footpaths from the DTM zig-zag: drop hairpin vertices, then Chaikin-smooth (ends kept)."""
    pts = [p for p in pc]
    changed = True
    while changed and len(pts) > 2:
        changed = False
        for k in range(1, len(pts) - 1):
            a, b = pts[k] - pts[k - 1], pts[k + 1] - pts[k]
            la, lb = np.linalg.norm(a), np.linalg.norm(b)
            if la < 1e-6 or lb < 1e-6 or np.degrees(np.arccos(np.clip(a @ b / (la * lb), -1, 1))) > max_turn_deg:
                del pts[k]
                changed = True
                break
    pc = np.array(pts)
    for _ in range(iters):
        if len(pc) < 3:
            break
        q = [pc[0]]
        for k in range(len(pc) - 1):
            q += [0.75 * pc[k] + 0.25 * pc[k + 1], 0.25 * pc[k] + 0.75 * pc[k + 1]]
        q.append(pc[-1])
        pc = np.array(q)
    return pc


class Loop:
    """Ring road centre line + per-point profile parameters; signed distance queries."""

    def __init__(self, P, centre):
        self.P = P
        self.n = len(P)
        self.T, self.N = _loop_frames(P, centre)

    def nearest(self, Q, chunk=262144):
        """For points Q (k x 2): signed distance (inland +), segment index, fraction. The loop
        vertex nearest each point comes from a spatial index, then only the segments next to it
        are measured (the loop is smooth and finely sampled, so the nearest segment is one of
        them); a brute force over every segment took most of an hour on a big map."""
        import shapely
        A = self.P
        B = np.roll(self.P, -1, axis=0)
        AB = B - A
        L2 = np.maximum((AB ** 2).sum(1), 1e-9)
        tree = shapely.STRtree(shapely.points(A))
        d_out = np.empty(len(Q))
        i_out = np.empty(len(Q), dtype=np.int64)
        f_out = np.empty(len(Q))
        offs = np.array([-3, -2, -1, 0, 1, 2])
        for k in range(0, len(Q), chunk):
            q = Q[k:k + chunk]
            qi, ti = tree.query_nearest(shapely.points(q))
            _u, first = np.unique(qi, return_index=True)
            near = ti[first]
            cand = (near[:, None] + offs[None]) % self.n                  # (m, 6) segment indices
            a, ab, l2 = A[cand], AB[cand], L2[cand]
            t = np.clip(((q[:, None, :] - a) * ab).sum(-1) / l2, 0, 1)
            proj = a + t[..., None] * ab
            dist2 = ((q[:, None, :] - proj) ** 2).sum(-1)
            j = dist2.argmin(1)
            rows = np.arange(len(q))
            i = cand[rows, j]
            pr = proj[rows, j]
            f = t[rows, j]
            # outward normal interpolated along the segment
            n = self.N[i] * (1 - f)[:, None] + self.N[(i + 1) % self.n] * f[:, None]
            side = -np.sign(((q - pr) * n).sum(1))
            side[side == 0] = 1
            d_out[k:k + chunk] = np.sqrt(dist2[rows, j]) * side
            i_out[k:k + chunk] = i
            f_out[k:k + chunk] = f
        return d_out, i_out, f_out

    def interp(self, arr, i, f):
        return arr[i] * (1 - f) + arr[(i + 1) % self.n] * f


def value_noise(shape, cell, rng):
    """Smooth random field in -1..1: random values on a coarse grid of `cell` samples, bicubic-ish
    (smoothstep) interpolated."""
    rows, cols = shape
    gr, gc = rows // cell + 3, cols // cell + 3
    g = rng.uniform(-1.0, 1.0, (gr, gc))
    r = np.arange(rows) / cell
    c = np.arange(cols) / cell
    r0, c0 = r.astype(int), c.astype(int)
    fr, fc = r - r0, c - c0
    fr, fc = fr * fr * (3 - 2 * fr), fc * fc * (3 - 2 * fc)
    a = g[r0][:, c0]
    b = g[r0][:, c0 + 1]
    cc = g[r0 + 1][:, c0]
    d = g[r0 + 1][:, c0 + 1]
    top = a + (b - a) * fc[None, :]
    bot = cc + (d - cc) * fc[None, :]
    return top + (bot - top) * fr[:, None]


def grid_distance(mask, step, limit):
    """Approximate distance (m) from each cell to the nearest True cell of mask, up to limit."""
    dist = np.where(mask, 0.0, np.inf)
    cur = mask.copy()
    for k in range(1, int(limit / step) + 2):
        p = np.pad(cur, 1)
        grown = p[1:-1, 1:-1] | p[:-2, 1:-1] | p[2:, 1:-1] | p[1:-1, :-2] | p[1:-1, 2:]
        dist[grown & ~cur] = k * step
        cur = grown
    return dist


def relief(shape, step, rng, real, amp, ramp):
    """Irregular hills and dips (several octaves) on cells that are not real data, fading in with
    the distance from the real data."""
    n = np.zeros(shape, np.float32)
    for cell_m, w in ((180.0, 1.0), (90.0, 0.55), (40.0, 0.3), (18.0, 0.15)):
        n += w * value_noise(shape, max(2, int(cell_m / step)), rng)
    n = (n / 2.0 * amp).astype(np.float32)
    if real.all():
        return np.zeros(shape, np.float32)
    d = grid_distance(real, step, ramp)
    t = np.clip(d / ramp, 0.0, 1.0)
    return (n * (t * t * (3 - 2 * t))).astype(np.float32)


EXTEND_MAX = 320.0             # m: longest stretch of made-up road from a cut-off end to the ring road


def _extend_to_ring(roads, buildings, dist_of, h_at, fake_mask, ox, oz, step, r0):
    """A road the exports cut off at the edge of the real ground just stops in the made-up land
    around it. Carry each such dead end on, straight along its last direction, to the ring road
    (or to another road it reaches first: a junction), unless a building is in the way."""
    if fake_mask is None:
        return 0
    rows, cols = fake_mask.shape
    def made_up(p):
        c, r = int((p[0] - ox) / step), int((p[1] - oz) / step)
        return not (0 <= r < rows and 0 <= c < cols) or bool(fake_mask[r, c])
    CELL = 16.0
    grid = {}
    for k, r in enumerate(roads):
        for q in r["points"]:
            grid.setdefault((int(q[0] // CELL), int(q[2] // CELL)), []).append((k, np.array([q[0], q[2]])))
    def near(p, rad, skip):
        best = None
        cx, cy = int(p[0] // CELL), int(p[1] // CELL)
        for i in (cx - 1, cx, cx + 1):
            for j in (cy - 1, cy, cy + 1):
                for k, v in grid.get((i, j), []):
                    if k != skip:
                        d = float(np.linalg.norm(v - p))
                        if d < rad and (best is None or d < best[0]):
                            best = (d, v)
        return best
    bc = [(np.mean(np.array(b["footprint"]), 0), float(np.max(np.linalg.norm(np.array(b["footprint"]) - np.mean(np.array(b["footprint"]), 0), axis=1))))
          for b in buildings]
    bgrid = {}
    for c, rad in bc:
        bgrid.setdefault((int(c[0] // 32), int(c[1] // 32)), []).append((c, rad))
    def blocked(p):
        cx, cy = int(p[0] // 32), int(p[1] // 32)
        for i in (cx - 1, cx, cx + 1):
            for j in (cy - 1, cy, cy + 1):
                for c, rad in bgrid.get((i, j), []):
                    if np.linalg.norm(c - p) < rad + 2.5:
                        return True
        return False
    n = 0
    for k, r in enumerate(roads):
        pts = r["points"]
        if len(pts) < 2:
            continue
        for end in (0, 1):
            P = np.array([[q[0], q[2]] for q in (pts[:4] if end == 0 else pts[-4:])])
            p = P[0] if end == 0 else P[-1]
            q = P[-1] if end == 0 else P[0]
            d = p - q
            if np.linalg.norm(d) < 1e-6:
                continue
            d /= np.linalg.norm(d)
            if near(p, 6.0, k) is not None:
                continue                                # meets another road already
            if float(dist_of([p])[0]) < r0 + 3.0 or not made_up(p + d * 20.0):
                continue                                # by the ring road, or real map carries on
            ext = []
            x = p.copy()
            ok = False
            for _ in range(int(EXTEND_MAX / 4.0)):
                x = x + d * 4.0
                if blocked(x):
                    break
                dd = float(dist_of([x])[0])
                if dd <= 0.0:
                    ext.append(x)                       # on the ring road's line (it joins within 6 m)
                    ok = True
                    break
                hit = near(x, 5.0, k)
                if hit is not None:
                    ext.append(hit[1])
                    ok = True
                    break
                ext.append(x.copy())
            if not ok or not ext:
                continue
            new = [[round(float(a[0]), 3), round(float(h_at(a[0], a[1])), 3), round(float(a[1]), 3)] for a in ext]
            r["points"] = (new[::-1] + list(pts)) if end == 0 else (list(pts) + new)
            pts = r["points"]
            n += 1
    return n


def apply(hm_in, meta, buildings, roads, trees, landmarks, green, sidewalk_width, log, fake_mask=None):
    rng = np.random.default_rng(SEED)
    sea = SEA_LEVEL
    step = meta["step"]
    # the loop is laid out on the original square ...
    ox, oz = meta["origin"]
    sx, sz = meta["size"]
    centre = np.array([ox + sx / 2, oz + sz / 2])
    # ... on a heightmap grown by PAD (edge values) so slopes and sea bed have room
    pad = int(round(PAD / step))
    hm = np.pad(hm_in, pad, mode="edge").astype(np.float32)
    # the padding is made-up ground: give it hills and dips instead of flat stretched edges
    real = np.zeros(hm.shape, bool)
    real[pad:-pad, pad:-pad] = True
    if fake_mask is not None:
        real[pad:-pad, pad:-pad] &= ~fake_mask
    hm += relief(hm.shape, step, rng, real, RELIEF_AMP, RELIEF_RAMP)
    rows, cols = hm.shape
    gox, goz = ox - pad * step, oz - pad * step
    gsx, gsz = (cols - 1) * step, (rows - 1) * step
    hm0 = hm.copy()

    def h_at(x, z, grid=hm):
        c = np.clip((np.asarray(x) - gox) / step, 0, cols - 1.001)
        r = np.clip((np.asarray(z) - goz) / step, 0, rows - 1.001)
        c0, r0 = np.floor(c).astype(int), np.floor(r).astype(int)
        fc, fr = c - c0, r - r0
        return (grid[r0, c0] * (1 - fc) * (1 - fr) + grid[r0, c0 + 1] * fc * (1 - fr)
                + grid[r0 + 1, c0] * (1 - fc) * fr + grid[r0 + 1, c0 + 1] * fc * fr)

    half_road = ROAD_WIDTH / 2 + sidewalk_width
    R0 = half_road + SHOULDER

    # ---- loop shape: wobbly superellipse --------------------------------------------
    th = np.linspace(0, 2 * np.pi, 4000, endpoint=False)
    m = np.full_like(th, LOOP_INSET)
    for amp, k in LOOP_WOBBLE:
        m += amp * np.sin(k * th + rng.uniform(0, 2 * np.pi))
    walk = np.cumsum(rng.normal(0.0, 1.0, th.size))
    walk -= np.linspace(0, walk[-1], th.size)            # closes the loop
    walk = _circular_smooth(walk, 90)
    walk = (walk - walk.mean()) / (walk.std() + 1e-9)
    m += LOOP_NOISE * walk
    a, b = sx / 2 - m, sz / 2 - m
    e = 2.0 / SUPERELLIPSE_N
    P = np.stack([centre[0] + a * np.sign(np.cos(th)) * np.abs(np.cos(th)) ** e,
                  centre[1] + b * np.sign(np.sin(th)) * np.abs(np.sin(th)) ** e], axis=1)
    P = _resample_closed(P, LOOP_STEP)
    lim_lo = np.array([gox, goz]) + MIN_SEA_GAP + R0 + 30.0
    lim_hi = np.array([gox + gsx, goz + gsz]) - MIN_SEA_GAP - R0 - 30.0

    # protected buildings (radio mast, police/hospital/fire): push the road seaward around them
    protected = {i for i, b in enumerate(buildings) if b.get("kind") == "tower" or b.get("feature")}
    # villages and towns on the map (Pedra de Lume, Palmeira, where the loop rounds off): the coast
    # bends out round all of their buildings instead of drowning them
    # (only villages well away from the town: Ribeira Funda, say, is a part of Espargos)
    # (Palmeira is a "town" in OSM: any village or town but Espargos itself counts)
    town = [np.array(pl["pos"], float) for pl in landmarks.get("places", []) if pl.get("name") == "Espargos"]
    villages = [np.array(pl["pos"], float) for pl in landmarks.get("places", [])
                if pl.get("type") in ("village", "town") and pl.get("name") != "Espargos"
                and gox < pl["pos"][0] < gox + gsx and goz < pl["pos"][1] < goz + gsz
                and all(np.linalg.norm(np.array(pl["pos"], float) - t) > VILLAGE_FROM_TOWN for t in town)]
    village_b = set()
    for i, b in enumerate(buildings):
        c = np.array(b["footprint"], float).mean(0)
        if any(np.linalg.norm(c - v) < VILLAGE_REACH for v in villages):
            protected.add(i)
            village_b.add(i)
    if villages:
        log(f"ring road: keeps clear of {len(villages)} village(s)")
    prot = [p for i in protected for p in buildings[i]["footprint"]]
    # how wide a bulge each point pushes in the loop (m along it): a village is pushed out as one
    # broad bulge (narrow ones per house tied the loop in knots round each of them)
    sig = [VILLAGE_BULGE if i in village_b else 45.0 for i in protected for _p in buildings[i]["footprint"]]
    # sports grounds mostly inside the loop (the stadium) also keep the road off them
    loop0 = Loop(P, centre)
    for a_ in landmarks.get("areas", []):
        poly = np.array(a_["polygon"], dtype=np.float64)
        if a_["kind"] in ("stadium", "pitch", "pool") and loop0.nearest(poly.mean(0)[None])[0][0] > 15.0:
            for k in range(len(poly)):
                q0, q1 = poly[k], poly[(k + 1) % len(poly)]
                steps = max(1, int(np.linalg.norm(q1 - q0) / 5.0))
                prot += [q0 + (q1 - q0) * t for t in np.arange(steps) / steps]
                sig += [45.0] * steps
    prot_pts = np.array(prot) if prot else np.zeros((0, 2))
    prot_sig = np.array(sig, float)
    for _ in range(12):
        loop = Loop(P, centre)
        if not len(prot_pts):
            break
        d, idx, _f = loop.nearest(prot_pts)
        need = R0 + PROTECT_GAP - d          # (d is signed: a point seaward of the loop needs more)
        if need.max() <= 0.5:
            break
        push = np.zeros(loop.n)
        s_idx = np.arange(loop.n)
        for k in np.where(need > 0)[0]:
            dist = np.minimum(np.abs(s_idx - idx[k]), loop.n - np.abs(s_idx - idx[k])) * LOOP_STEP
            push = np.maximum(push, (need[k] + 1.0) * np.exp(-(dist / prot_sig[k]) ** 2))
        P = _soft_clip(P + loop.N * push[:, None], lim_lo, lim_hi)
        P = _resample_closed(P, LOOP_STEP)
    P = _soft_clip(P, lim_lo, lim_hi)
    loop = Loop(P, centre)
    n = loop.n
    log(f"ring road: {n * LOOP_STEP:.0f} m loop, {n} points")

    # ---- ring road height: smoothed terrain, port dip, grade limit ------------------------
    H = _circular_smooth(h_at(P[:, 0], P[:, 1]), SMOOTH_WINDOW / LOOP_STEP)
    # port: lowest ring road point on the middle stretch of the east coast
    east = np.where((loop.N[:, 0] > 0.85) & (np.abs(P[:, 1] - centre[1]) < 0.3 * sz))[0]
    port_i = int(east[np.argmin(H[east])]) if len(east) else None
    if port_i is not None:
        # level along the whole quay, then climbing back to the terrain
        cone = np.array([ROAD_MIN_HEIGHT + 0.1 + MAX_GRADE * max(0.0, _along(i, port_i, n, LOOP_STEP)
                                                                  - PORT_HALF - PORT_BLEND) for i in range(n)])
        H = np.minimum(H, cone)
    for _ in range(3):   # largest MAX_GRADE-Lipschitz profile below H (cuts peaks)
        for i in range(2 * n):
            j = i % n
            H[j] = min(H[j], H[j - 1] + MAX_GRADE * LOOP_STEP)
        for i in range(2 * n, 0, -1):
            j = i % n
            H[j] = min(H[j], H[(j + 1) % n] + MAX_GRADE * LOOP_STEP)
    H = np.maximum(H, ROAD_MIN_HEIGHT)

    # ---- seaward profile per loop point -------------------------------------------------
    # room to the square edge along the outward normal
    room = np.full(n, np.inf)
    for axis, lo, hi in ((0, gox, gox + gsx), (1, goz, goz + gsz)):
        nn = loop.N[:, axis]
        with np.errstate(divide="ignore", invalid="ignore"):
            t_hi = np.where(nn > 1e-6, (hi - P[:, axis]) / nn, np.inf)
            t_lo = np.where(nn < -1e-6, (lo - P[:, axis]) / nn, np.inf)
        room = np.minimum(room, np.minimum(t_hi, t_lo))
    room -= MIN_SEA_GAP
    noise = _circular_smooth(rng.uniform(0, 1, n), 60 / LOOP_STEP)
    noise = (noise - noise.min()) / max(np.ptp(noise), 1e-6)
    wb = np.interp(H - sea, [2, 6, 12, 20], [26, 20, 9, 3]) * (0.75 + 0.5 * noise)
    # embankment / rocky slope down to the beach: wider where higher, wobbling along the coast
    noise2 = _circular_smooth(rng.uniform(0, 1, n), 40 / LOOP_STEP)
    noise2 = (noise2 - noise2.min()) / max(np.ptp(noise2), 1e-6)
    E = np.maximum(3.0, (H - BEACH_TOP) * (1.4 + 0.9 * noise2))
    over = R0 + E + wb - room
    wb = np.where(over > 0, np.maximum(3.0, wb - over), wb)
    over = R0 + E + wb - room
    E = np.where(over > 0, np.maximum(1.5, E - over), E)
    wp = np.zeros(n)
    if port_i is not None:
        al = np.array([_along(i, port_i, n, LOOP_STEP) for i in range(n)])
        wp = 1.0 - _smoothstep(PORT_HALF, PORT_HALF + PORT_BLEND, al)
    coast_d = R0 + E + wb
    coast_d = coast_d * (1 - wp) + (R0 + PORT_APRON) * wp
    beach_d = (R0 + E) * (1 - wp) + (R0 + PORT_APRON) * wp

    # ---- new heightmap ---------------------------------------------------------------
    # in bands of rows: the whole grid at once held ten full-size float arrays (3 GB on the
    # 10 km map with Palmeira, which made the converter crawl at its memory cap)
    mask = np.zeros((rows, cols), np.float32)
    for r0 in range(0, rows, COAST_BAND_ROWS):
        r1 = min(rows, r0 + COAST_BAND_ROWS)
        gx, gz = np.meshgrid(gox + np.arange(cols) * step, goz + np.arange(r0, r1) * step)
        G = np.stack([gx.ravel(), gz.ravel()], axis=1)
        d, gi, gf = loop.nearest(G)
        Hp = loop.interp(H, gi, gf)
        Ep = loop.interp(E, gi, gf)
        Wp = loop.interp(wb, gi, gf)
        Pp = loop.interp(wp, gi, gf)
        h0 = hm0[r0:r1].ravel().astype(np.float64)
        hn = np.empty_like(h0)
        inland = d >= 0
        # inland: flat terrace under the road, then blend back to the original ground
        di = d[inland]
        Wt = np.clip(np.abs(h0[inland] - Hp[inland]) * 2.0 + 6.0, 8.0, 45.0)
        w = _smoothstep(0.0, Wt, di - R0)
        hn[inland] = Hp[inland] + (h0[inland] - Hp[inland]) * w
        # seaward: road terrace, embankment, beach, sea bed (or the port quay)
        s = ~inland
        v = -d[s] - R0
        He, Ee, We = Hp[s], Ep[s], Wp[s]
        # rugged slope: a little 2D noise, strongest half way down
        t_e = np.clip(v / np.maximum(Ee, 1e-3), 0, 1)
        rough = (np.sin(G[s, 0] * 0.21 + np.sin(G[s, 1] * 0.13) * 2.0) * np.sin(G[s, 1] * 0.17 + G[s, 0] * 0.05)
                 * np.minimum(He - BEACH_TOP, 20.0) * 0.12 * np.sin(t_e * np.pi))
        emb = BEACH_TOP + (He - BEACH_TOP) * (1.0 - _smoothstep(0.0, Ee, v)) + rough
        beach = BEACH_TOP + (sea - 0.3 - BEACH_TOP) * np.clip((v - Ee) / We, 0, 1) ** 1.15
        bed = sea - 0.3 - np.minimum((v - Ee - We) * 0.12, SEA_BED_DEPTH - 0.3)
        normal = np.where(v <= Ee, emb, np.where(v <= Ee + We, beach, bed))
        # the ground drops to the port floor already under the last metres of the apron: the
        # heightmap's 2 m cells would otherwise ramp up out of the water in front of the quay wall
        # (a 68° slope a swimmer bumps into), hidden under the apron's own deck instead
        cut = PORT_APRON - PORT_CUT
        port = np.where(v <= cut, He, np.where(v <= cut + 1.0,
                        He + (sea - PORT_DEPTH - He) * (v - cut),
                        sea - PORT_DEPTH - np.minimum(np.maximum(v - PORT_APRON - 1.0, 0.0) * 0.08, SEA_BED_DEPTH - PORT_DEPTH)))
        prof = normal * (1 - Pp[s]) + port * Pp[s]
        hn[s] = np.where(v <= 0, He, prof)
        hm[r0:r1, :] = hn.reshape(r1 - r0, cols).astype(np.float32)
        # beach / sea-bed mask (1 seaward of the road shoulder, except the port apron)
        mask[r0:r1] = ((d < -(R0 + 0.5)) & ~((Pp > 0.5) & (-d - R0 <= PORT_APRON + 0.5))).reshape(r1 - r0, cols)
    log(f"coast: sea level {sea}, ring road height {H.min():.1f}..{H.max():.1f} m, "
        f"beach width {wb.min():.0f}..{wb.max():.0f} m")


    def dist_of(pts):
        return loop.nearest(np.asarray(pts, dtype=np.float64).reshape(-1, 2))[0]

    # ---- buildings ---------------------------------------------------------------------
    kept = []
    removed_edge = removed_ground = 0
    for i, b in enumerate(buildings):
        fp = np.array(b["footprint"])
        if i not in protected:
            if dist_of(fp).min() < R0 + 2.0:
                removed_edge += 1
                continue
            if np.abs(h_at(fp[:, 0], fp[:, 1]) - h_at(fp[:, 0], fp[:, 1], hm0)).max() > BUILDING_MAX_CHANGE:
                removed_ground += 1
                continue
        gh = h_at(fp[:, 0], fp[:, 1])
        b["base"] = round(float(gh.min()), 3)
        b["top_ground"] = round(float(gh.max()), 3)
        kept.append(b)
    for k, b in enumerate(kept):
        b["id"] = k
    log(f"buildings: removed {removed_edge} cut by the coast / ring road, "
        f"{removed_ground} on reshaped ground; {len(kept)} left")
    if removed_edge + removed_ground > MAX_REMOVED_SHARE * len(buildings):
        raise RuntimeError(f"coast: the ring road would remove {removed_edge + removed_ground} of "
                           f"{len(buildings)} buildings; its shape went wrong (see the protected pushes)")

    # ---- roads: cut at the ring road centre line --------------------------------------------
    new_roads = []
    dropped = 0
    for r in roads:
        pts = np.array([[q[0], q[2]] for q in r["points"]])
        dd = dist_of(pts)
        pieces, cur = [], []
        for k in range(len(pts)):
            if dd[k] >= 0:
                if not cur and k > 0 and dd[k - 1] < 0:
                    t = dd[k - 1] / (dd[k - 1] - dd[k])
                    cur.append(pts[k - 1] + (pts[k] - pts[k - 1]) * t)
                cur.append(pts[k])
            elif cur:
                t = dd[k - 1] / (dd[k - 1] - dd[k])
                cur.append(pts[k - 1] + (pts[k] - pts[k - 1]) * t)
                pieces.append(np.array(cur))
                cur = []
        if cur:
            pieces.append(np.array(cur))
        for pc in pieces:
            if len(pc) < 2:
                continue
            length = float(np.linalg.norm(np.diff(pc, axis=0), axis=1).sum())
            if length < 12.0:
                dropped += 1
                continue
            # pieces running along inside the road corridor would double the ring road
            samp = np.concatenate([pc[j] + (pc[j + 1] - pc[j]) * np.linspace(0, 1, 6, endpoint=False)[:, None]
                                   for j in range(len(pc) - 1)])
            if np.mean(dist_of(samp) < R0 + 3.0) > 0.5:
                dropped += 1
                continue
            if r["class"] == "path":
                pc = _smooth_path(pc)
            nr = dict(r)
            nr["points"] = [[round(float(x), 3), round(float(h_at(x, z)), 3), round(float(z), 3)] for x, z in pc]
            new_roads.append(nr)
    # ---- roads the exports cut off at the map's outer edge: carried on to the ring road --------
    n_ext = _extend_to_ring(new_roads, kept, dist_of, h_at, fake_mask, ox, oz, step, R0)
    log(f"roads: {n_ext} dead ends at the map's edge carried on to the ring road")
    ring = {
        "class": "major", "width": ROAD_WIDTH, "sidewalk": True, "sidewalk_width": sidewalk_width,
        "building_density": 0.0, "name": ROAD_NAME, "ring": True,
        "points": [[round(float(x), 3), round(float(h + 0.0), 3), round(float(z), 3)]
                   for (x, z), h in zip(np.vstack([P, P[:1]]), np.append(H, H[0]))],
    }
    new_roads.append(ring)
    for k, r in enumerate(new_roads):
        r["id"] = k
    log(f"roads: {len(roads)} -> {len(new_roads)} (cut at the ring road, {dropped} stubs dropped, +ring road)")

    # ---- trees, green areas, landmarks -----------------------------------------------------
    tp = np.array([[t["pos"][0], t["pos"][2]] for t in trees]) if trees else np.zeros((0, 2))
    td = dist_of(tp) if len(tp) else np.zeros(0)
    new_trees = []
    for t, dt in zip(trees, td):
        x, z = t["pos"][0], t["pos"][2]
        if dt < R0 + 1.5 or abs(h_at(x, z) - h_at(x, z, hm0)) > 1.0:
            continue
        t["pos"][1] = round(float(h_at(x, z)), 3)
        new_trees.append(t)
    new_green = [g for g in green if dist_of(np.mean(np.array(g), axis=0)).min() >= R0]
    areas = []
    for a in landmarks.get("areas", []):
        if dist_of(a["polygon"]).min() >= R0 + 1.0:
            areas.append(a)
    points = [p for p in landmarks.get("points", []) if dist_of(p["pos"]).min() >= R0 + 2.0]
    log(f"trees {len(trees)} -> {len(new_trees)}, landmark areas {len(landmarks.get('areas', []))} -> {len(areas)}, "
        f"points {len(landmarks.get('points', []))} -> {len(points)}")
    landmarks["areas"] = areas
    landmarks["points"] = points

    # ---- palms on the upper beach ---------------------------------------------------------
    palms = []
    i = 0
    while i < n:
        if wb[i] >= 10.0 and wp[i] < 0.05:
            q = P[i] + loop.N[i] * (R0 + E[i] + 2.0 + rng.uniform(0, 4.0)) + loop.T[i] * rng.uniform(-3, 3)
            y = float(h_at(q[0], q[1]))
            if y > sea + 0.6:
                palms.append([round(float(q[0]), 2), round(y, 3), round(float(q[1]), 2)])
            i += int(rng.integers(4, 9))
        else:
            i += 1

    # ---- port ------------------------------------------------------------------------------
    port = None
    if port_i is not None:
        win = [j % n for j in range(port_i - int(PORT_HALF / LOOP_STEP), port_i + int(PORT_HALF / LOOP_STEP) + 1)]
        port = {
            "index": port_i,
            "height": round(float(H[port_i]), 3),
            "road_edge": round(R0 - SHOULDER, 3),
            "apron": PORT_APRON,
            "depth": PORT_DEPTH,
            "half_length": PORT_HALF,
            "center": [round(float(v), 3) for v in P[port_i] + loop.N[port_i] * (R0 + PORT_APRON * 0.5)],
            "quay_mid": [round(float(v), 3) for v in P[port_i] + loop.N[port_i] * (R0 + PORT_APRON)],
            "tangent": [round(float(v), 4) for v in loop.T[port_i]],
            "normal": [round(float(v), 4) for v in loop.N[port_i]],
            "inner": [[round(float(v), 3) for v in P[j] + loop.N[j] * (R0 - SHOULDER)] for j in win],
            "quay": [[round(float(v), 3) for v in P[j] + loop.N[j] * (R0 + PORT_APRON)] for j in win],
        }
        log(f"port at loop point {port_i}: ({P[port_i][0]:.0f}, {P[port_i][1]:.0f}), quay height {H[port_i]:.1f} m")

    coast = {
        "sea_level": sea,
        "road_name": ROAD_NAME,
        "road_half_width": round(half_road, 3),
        # per loop point: x, z, road height, outward normal x/z, distance to the shoreline, port weight,
        # distance to the top of the beach
        "loop": [[round(float(P[j][0]), 3), round(float(P[j][1]), 3), round(float(H[j]), 3),
                  round(float(loop.N[j][0]), 4), round(float(loop.N[j][1]), 4),
                  round(float(coast_d[j]), 3), round(float(wp[j]), 3),
                  round(float(beach_d[j]), 3)] for j in range(n)],
        "palms": palms,
        "port": port,
    }
    log(f"palms: {len(palms)}")
    return hm, (gox, goz), (gsx, gsz), kept, new_roads, new_trees, new_green, coast, mask


if __name__ == "__main__":
    # run the coast step alone on a checkpoint written by convert_maps.py (CONVERT_CHECKPOINT)
    import faulthandler
    import pickle
    import sys
    import time
    faulthandler.dump_traceback_later(300, repeat=True)
    t0 = time.monotonic()
    with open(sys.argv[1], "rb") as fh:
        ck = pickle.load(fh)
    out = apply(ck["hm"], ck["meta"], ck["buildings"], ck["roads"], ck["trees"], ck["landmarks"],
                ck["green"], ck["sidewalk"], lambda *a: print(f"[coast {time.monotonic() - t0:6.0f}s]", *a, flush=True),
                fake_mask=ck["fake"])
    print(f"[coast] done in {time.monotonic() - t0:.0f} s")
