"""OpenStreetMap layer for convert_maps.py: landmarks, POI names, street and district names.

The OSM extract (data/osm/espargos.osm, see fetch_osm.py) is in lat/lon. It is projected to local
metres, then aligned to the topoexport map by matching building centroids (same rigid ICP as the
cadmapper alignment). Everything is then output in Godot XZ.

Adds to the converter output:
  - buildings.json: optional "kind", "name", "signs", "front" (facade facing the nearest road)
    and "feature" (police / hospital / fire_station: the three special buildings)
  - roads.json: optional "name" (street name)
  - landmarks.json: areas (pitches, stadium, plazas, pools), points (monuments, ...), places
"""
import math
from pathlib import Path
import xml.etree.ElementTree as ET

import numpy as np

ALIGN_MAX_RESIDUAL = 3.0
STREET_MATCH_DIST = 9.0
FIRE_STATION_NAME = "Bombeiros do Sal"   # no fire station in OSM inside the map: one is chosen

# kind, priority. Higher priority wins when several POIs land on one building.
# kinds whose whole block shares the look when the block is split into sections
COMPOUND_KINDS = ("police", "hospital", "fire_station", "church", "school", "civic", "market")


def classify(t):
    a, s = t.get("amenity"), t.get("shop")
    if a == "police":
        return "police", 100
    if a == "fire_station":
        return "fire_station", 100
    if a in ("hospital", "clinic", "doctors") or t.get("healthcare") in ("hospital", "clinic"):
        return "hospital", 90
    if a == "place_of_worship" or t.get("building") in ("church", "chapel", "cathedral"):
        return "church", 80
    if a in ("school", "kindergarten", "college", "university") or t.get("office") == "educational_institution":
        return "school", 70
    if a in ("townhall", "library", "post_office", "theatre", "social_centre", "social_facility",
             "community_centre", "courthouse"):
        return "civic", 60
    if s in ("mall", "supermarket") or a == "marketplace":
        return "market", 50
    if t.get("tourism") in ("hotel", "guest_house", "apartment", "hostel"):
        return "hotel", 40
    if t.get("leisure") in ("sports_centre", "fitness_centre"):
        return "sports", 40
    if t.get("man_made") in ("tower", "mast", "communications_tower"):
        return "tower", 45
    if t.get("man_made") in ("storage_tank", "water_tower", "water_works"):
        return "tank", 45
    if s or a in ("restaurant", "cafe", "bar", "fast_food", "bank", "pharmacy", "pub") or t.get("office"):
        return "shop", 20
    return None, 0


ALIGN = None    # (R, T) of the last accepted alignment: osm_ground.py reuses it

# names we write differently from OSM (local usage): the hill is Morro Curral, as its street
NAME_FIXES = {"Monte Curral": "Morro Curral"}


def parse_osm(path):
    root = ET.parse(path).getroot()
    b = root.find("bounds")
    lat0 = (float(b.get("minlat")) + float(b.get("maxlat"))) / 2
    lon0 = (float(b.get("minlon")) + float(b.get("maxlon"))) / 2
    nodes, pois, ways = {}, [], []
    for el in root:
        tags = {x.get("k"): x.get("v") for x in el.findall("tag")}
        if tags.get("name") in NAME_FIXES:
            tags["name"] = NAME_FIXES[tags["name"]]
        if el.tag == "node":
            nodes[el.get("id")] = (float(el.get("lat")), float(el.get("lon")))
            if tags:
                pois.append((el.get("id"), tags))
        elif el.tag == "way":
            ways.append((tags, [nd.get("ref") for nd in el.findall("nd")]))
    kx = 111320.0 * math.cos(math.radians(lat0))
    ky = 110574.0

    def proj(ids):
        ll = [nodes[i] for i in ids if i in nodes]
        return np.array([((lo - lon0) * kx, (la - lat0) * ky) for la, lo in ll]).reshape(-1, 2)

    return {
        "lat0": lat0, "lon0": lon0,
        "pois": [(t, proj([i])[0]) for i, t in pois],
        "ways": [(t, proj(ids)) for t, ids in ways if len(ids) >= 2],
    }


def point_in_poly(p, poly):
    x, y = p
    inside = False
    n = len(poly)
    for i in range(n):
        x1, y1 = poly[i]
        x2, y2 = poly[(i + 1) % n]
        if (y1 > y) != (y2 > y) and x < (x2 - x1) * (y - y1) / (y2 - y1 + 1e-12) + x1:
            inside = not inside
    return inside


def poly_area(p):
    p = np.asarray(p)
    return 0.5 * float(np.sum(p[:, 0] * np.roll(p[:, 1], -1) - np.roll(p[:, 0], -1) * p[:, 1]))


def edge_dist(p, poly):
    poly = np.asarray(poly)
    a, b = poly, np.roll(poly, -1, axis=0)
    ab = b - a
    t = np.clip(((p - a) * ab).sum(1) / np.maximum((ab ** 2).sum(1), 1e-9), 0, 1)
    return float(np.min(np.linalg.norm(a + t[:, None] * ab - p, axis=1)))


def min_area_rect(poly):
    """Oriented bounding rectangle: centre, (long, short) size, angle of the long axis."""
    pts = np.asarray(poly)
    best = None
    for i in range(len(pts)):
        e = pts[(i + 1) % len(pts)] - pts[i]
        if np.hypot(*e) < 1e-6:
            continue
        ang = math.atan2(e[1], e[0])
        c, s = math.cos(ang), math.sin(ang)
        R = np.array([[c, s], [-s, c]])
        q = pts @ R.T
        lo, hi = q.min(0), q.max(0)
        area = float(np.prod(hi - lo))
        if best is None or area < best[0]:
            centre = ((lo + hi) / 2) @ R
            best = (area, centre, hi - lo, ang)
    _, centre, size, ang = best
    if size[1] > size[0]:
        size = size[::-1]
        ang += math.pi / 2
    return centre, size, ang


PITCH_ROAD_MARGIN = 1.5      # m between a pitch's lines and the road (or sidewalk) edge


def clear_of_roads(centre, size, ang, disks):
    """Shrink an oriented rectangle (a pitch) until no road disk overlaps it: each overlap is
    cleared by moving whichever side loses the least area. Returns centre, size, area cut."""
    c, s_ = math.cos(ang), math.sin(ang)
    R = np.array([[c, s_], [-s_, c]])
    lo = np.array(centre) @ R.T - np.array(size) / 2
    hi = lo + np.array(size)
    area0 = float(np.prod(hi - lo))
    if len(disks):
        near = disks[np.hypot(disks[:, 0] - centre[0], disks[:, 1] - centre[1]) < np.hypot(*size) / 2 + disks[:, 2]]
        loc = near[:, :2] @ R.T if len(near) else np.zeros((0, 2))
        for _ in range(200):
            hit = None
            for (u, v), rad in zip(loc, near[:, 2] if len(near) else []):
                du = max(lo[0] - u, 0.0, u - hi[0])
                dv = max(lo[1] - v, 0.0, v - hi[1])
                if du * du + dv * dv < (rad - 0.005) ** 2 and hi[0] > lo[0] and hi[1] > lo[1]:
                    hit = (u, v, rad)
                    break
            if hit is None:
                break
            u, v, rad = hit
            w, h = hi - lo
            # (each cut clears the disk by a centimetre: an edge left exactly on a disk's rim
            # would count as touching it again, round after round)
            rc = rad + 0.01
            opts = [(max(0.0, u + rc - lo[0]) * h, 0, 0, u + rc), (max(0.0, hi[0] - (u - rc)) * h, 1, 0, u - rc),
                    (max(0.0, v + rc - lo[1]) * w, 0, 1, v + rc), (max(0.0, hi[1] - (v - rc)) * w, 1, 1, v - rc)]
            _cost, side, axis, val = min(opts)
            if side == 0:
                lo[axis] = val
            else:
                hi[axis] = val
    size2 = np.maximum(hi - lo, 0.0)
    centre2 = ((lo + hi) / 2) @ R
    return centre2, size2, area0 - float(np.prod(size2))


def obstacle_disks(roads, buildings):
    """Roads (surface + sidewalk + margin, every metre) and house walls (every 2 m) as disks
    (x, z, radius) a pitch must stay clear of."""
    disks = []
    for r in roads:
        p = np.array([[q[0], q[2]] for q in r["points"]])
        rad = r["width"] / 2 + r.get("sidewalk_width", 0.0) + PITCH_ROAD_MARGIN
        for a_, b_ in zip(p[:-1], p[1:]):
            n = max(1, int(np.linalg.norm(b_ - a_)))
            for k in range(n + 1):
                q = a_ + (b_ - a_) * k / n
                disks.append((q[0], q[1], rad, -1))
    for bi, bd in enumerate(buildings):
        f = np.asarray(bd["footprint"], float)
        for a_, b_ in zip(f, np.roll(f, -1, 0)):
            n = max(1, int(np.linalg.norm(b_ - a_) / 2.0))
            for k in range(n):
                q = a_ + (b_ - a_) * k / n
                disks.append((q[0], q[1], 1.0, bi))
    return np.array(disks) if disks else np.zeros((0, 4))


def without_houses_on(disks, buildings, centre, size, ang):
    """The obstacles minus the walls of houses standing on the pitch itself (they are taken
    away as stray footprints once the pitches are placed)."""
    if not len(disks):
        return disks
    u = np.array([math.cos(ang), math.sin(ang)])
    v = np.array([-math.sin(ang), math.cos(ang)])
    on = set()
    for bi, bd in enumerate(buildings):
        d = np.mean(np.asarray(bd["footprint"], float), 0) - centre
        if abs(d @ u) < size[0] / 2 and abs(d @ v) < size[1] / 2:
            on.add(bi)
    if not on:
        return disks
    return disks[~np.isin(disks[:, 3], list(on))]


def refit_pitches(landmarks, roads, buildings, log):
    """Fit the pitches again once the roads are final (the coast step adds the ring road and
    moves roads after the landmarks were placed): slide, then cut back; drop what is too small."""
    disks = obstacle_disks(roads, buildings)
    keep = []
    for a in landmarks.get("areas", []):
        if a["kind"] != "pitch" or a["size"][0] >= 90:
            keep.append(a)
            continue
        c0, s0 = np.array(a["center"]), np.array(a["size"])
        centre, size, cut = fit_pitch(c0, s0, a["angle"], without_houses_on(disks, buildings, c0, s0, a["angle"]))
        moved = float(np.linalg.norm(centre - np.array(a["center"])))
        if cut <= 0.5 and moved < 0.05:
            keep.append(a)
            continue
        ang = a["angle"]
        if size[1] > size[0]:
            size = size[::-1]
            ang += math.pi / 2
        if size[1] < 8 or size[0] < 12:
            log(f"landmarks: pitch at ({a['center'][0]:.0f}, {a['center'][1]:.0f}) dropped: no room clear of the final roads")
            continue
        log(f"landmarks: pitch at ({a['center'][0]:.0f}, {a['center'][1]:.0f}) moved {moved:.1f} m, cut {cut:.0f} m² clear of the final roads")
        ax = np.array([math.cos(ang), math.sin(ang)]) * size[0] / 2
        ay = np.array([-math.sin(ang), math.cos(ang)]) * size[1] / 2
        a.update(center=[_r(centre[0]), _r(centre[1])], size=[_r(size[0]), _r(size[1])], angle=_r(ang, 4),
                 polygon=_pts(np.array([centre - ax - ay, centre + ax - ay, centre + ax + ay, centre - ax + ay])))
        keep.append(a)
    landmarks["areas"] = keep


PITCH_SLIDE = 12.0           # m a pitch may move to get clear of a road before it is cut back


def fit_pitch(centre, size, ang, disks):
    """Clear a pitch of roads and houses: slide it up to PITCH_SLIDE m (keeping its size) and
    cut back what still overlaps, keeping the most pitch for the least move."""
    centre = np.asarray(centre, float)
    area0 = float(np.prod(size))
    c0, s0, cut0 = clear_of_roads(centre, size, ang, disks)
    if cut0 <= 0.5:
        return c0, s0, cut0
    u = np.array([math.cos(ang), math.sin(ang)])
    v = np.array([-math.sin(ang), math.cos(ang)])
    best = (area0 - cut0, c0, s0, cut0)
    steps = np.arange(-PITCH_SLIDE, PITCH_SLIDE + 0.1, 2.0)
    for du in steps:
        for dv in steps:
            if du == 0 and dv == 0:
                continue
            c, sz, cut = clear_of_roads(centre + u * du + v * dv, size, ang, disks)
            score = area0 - cut - 6.0 * math.hypot(du, dv)
            if score > best[0]:
                best = (score, c, sz, area0 - float(np.prod(sz)))
    return best[1], best[2], best[3]


def _r(v, n=3):
    return round(float(v), n)


def _pts(a):
    return [[_r(x), _r(z)] for x, z in a]


def apply(osm_path, topo_buildings_src, to_godot, h_at, buildings, roads, align, log, sections_csv=None):
    """Mutates buildings/roads (adds names, kinds) and returns the landmarks dict (or None)."""
    osm = parse_osm(osm_path)
    osm_bc = np.array([w.mean(0) for t, w in osm["ways"] if "building" in t and len(w) >= 3])
    topo_bc = np.array([p.mean(0) for p in topo_buildings_src])
    _s, R, T, resid, n_inl = align(osm_bc, topo_bc)
    log(f"OSM alignment: rotation {math.degrees(math.atan2(R[1, 0], R[0, 0])):.2f}°, "
        f"{n_inl} matched buildings, median residual {resid:.2f} m")
    if resid > ALIGN_MAX_RESIDUAL or n_inl < 50:
        log("WARNING: OSM alignment rejected; no landmarks")
        return None
    global ALIGN
    ALIGN = (R, T)

    def G(p):   # OSM local metres -> Godot XZ
        return to_godot(np.asarray(p) @ R.T + T)

    # big blocks -> separate buildings (Google Open Buildings, else procedural), before tagging
    if sections_csv is not None:
        import sections
        polys = sections.load(sections_csv, osm["lat0"], osm["lon0"]) if Path(sections_csv).exists() else []
        if not polys:
            log(f"no Open Buildings file at {sections_csv} (run tools/fetch_open_buildings.py)")
        groups = sections.apply(buildings, polys, topo_bc, to_godot, h_at, align, log)
    else:
        groups = []

    xs = [p for b in buildings for p in b["footprint"]]
    lo, hi = np.min(xs, 0) - 30, np.max(xs, 0) + 30

    def on_map(p):
        return lo[0] <= p[0] <= hi[0] and lo[1] <= p[1] <= hi[1]

    fps = [np.array(b["footprint"]) for b in buildings]
    cents = np.array([f.mean(0) for f in fps])
    areas = np.array([abs(poly_area(f)) for f in fps])

    def building_at(p, tol=5.0):
        near = np.argsort(np.linalg.norm(cents - p, axis=1))[:8]
        for i in near:
            if point_in_poly(p, fps[i]):
                return int(i)
        # inside a block that was split into sections, but between them (courtyard): the
        # biggest section of that block
        for orig, idx in groups:
            if point_in_poly(p, orig):
                return int(max(idx, key=lambda k: areas[k]))
        d = [(edge_dist(p, fps[i]), i) for i in near]
        dmin, i = min(d)
        return int(i) if dmin <= tol else None

    # ---- POIs and tagged buildings onto our footprints ------------------------
    tagged = {}   # building index -> {"kind", "prio", "name", "signs"}

    def tag(i, t, sign=True):
        kind, prio = classify(t)
        if not kind:
            return
        e = tagged.setdefault(i, {"kind": None, "prio": -1, "name": None, "signs": []})
        name = t.get("name")
        if prio > e["prio"]:
            e["kind"], e["prio"] = kind, prio
            if name:
                e["name"] = name
        elif name and not e["name"]:
            e["name"] = name
        if sign and name and name not in e["signs"]:
            e["signs"].append(name)

    for t, p in osm["pois"]:
        if "place" in t or "natural" in t or "highway" in t:
            continue
        g = G(p[None])[0]
        if on_map(g):
            i = building_at(g)
            if i is not None:
                tag(i, t)
    for t, w in osm["ways"]:
        if len(w) < 3 or "highway" in t:
            continue
        kind, _ = classify(t)
        if not kind:
            continue
        g = G(w)
        c = g.mean(0)
        if not on_map(c):
            continue
        if "building" in t:
            i = building_at(c, tol=6.0)
            if i is not None:
                tag(i, t)
        else:   # a site (school grounds, hospital grounds): every building inside it
            inside = [i for i in range(len(buildings)) if point_in_poly(cents[i], g)]
            for k, i in enumerate(sorted(inside, key=lambda i: -areas[i])):
                tag(i, t, sign=(k == 0))

    # ---- facade facing the street (for signs, doors) --------------------------
    segs = []
    for r in roads:
        p = np.array([[q[0], q[2]] for q in r["points"]])
        for a, b in zip(p[:-1], p[1:]):
            segs.append((a, b, r["width"] / 2 + r.get("sidewalk_width", 0.0), r["class"]))
    sa = np.array([s[0] for s in segs])
    sb = np.array([s[1] for s in segs])
    shw = np.array([s[2] for s in segs])
    smajor = np.array([s[3] == "major" for s in segs])

    def road_gap(p, major_only=False):
        ab = sb - sa
        t = np.clip(((p - sa) * ab).sum(1) / np.maximum((ab ** 2).sum(1), 1e-9), 0, 1)
        d = np.linalg.norm(sa + t[:, None] * ab - p, axis=1) - shw
        if major_only:
            d = np.where(smajor, d, np.inf)
        return float(d.min())

    def front(i, major_only=False):
        fp = fps[i]
        best = None
        for k in range(len(fp)):
            a, b = fp[k], fp[(k + 1) % len(fp)]
            ln = float(np.linalg.norm(b - a))
            if ln < 2.5:
                continue
            d = (b - a) / ln
            n = np.array([d[1], -d[0]])
            mid = (a + b) / 2
            if point_in_poly(mid + n * 0.3, fp):
                n = -n
            gap = road_gap(mid + n * 1.0, major_only)
            score = gap - min(ln, 12.0) * 0.4
            if best is None or score < best[0]:
                best = (score, mid, n, ln, gap)
        if best is None:
            return None, np.inf
        _, mid, n, ln, gap = best
        return [_r(mid[0]), _r(mid[1]), _r(n[0], 4), _r(n[1], 4), _r(ln)], gap

    # ---- blocks split into sections: a church / police / school... tag goes to the biggest
    # section of its block, and the other sections share the kind (walls, minimap colour)
    compound = {}
    for orig, idx in groups:
        hit = [i for i in idx if i in tagged and tagged[i]["kind"] in COMPOUND_KINDS]
        if not hit:
            continue
        best = max(hit, key=lambda i: tagged[i]["prio"])
        big = max(idx, key=lambda k: areas[k])
        if big != best and big not in tagged:
            tagged[big] = tagged.pop(best)
            best = big
        for i in idx:
            if i != best and i not in tagged:
                compound[i] = tagged[best]["kind"]

    # ---- the three featured buildings -----------------------------------------
    def pick(kind):
        c = [i for i, e in tagged.items() if e["kind"] == kind]
        # a real hospital / health centre by name beats a bigger clinic or doctor's office
        health = lambda i: kind == "hospital" and any(w in (tagged[i]["name"] or "").lower() for w in ("hospital", "saúde", "saude"))
        c.sort(key=lambda i: (not health(i), tagged[i]["name"] is None, -areas[i]))
        return c[0] if c else None

    features = {}
    for kind in ("police", "hospital", "fire_station"):
        i = pick(kind)
        if i is not None:
            features[kind] = i
    if "fire_station" not in features:
        town = cents.mean(0)
        best = None
        for i in range(len(buildings)):
            if i in tagged or not 150 <= areas[i] <= 900 or buildings[i]["height"] > 10:
                continue
            if any(np.linalg.norm(cents[i] - cents[j]) < 150 for j in features.values()):
                continue
            f, gap = front(i, major_only=True)
            if f is None or gap > 6.0 or f[4] < 10.0:
                continue
            score = float(np.linalg.norm(cents[i] - town))
            if best is None or score < best[0]:
                best = (score, i)
        if best:
            i = best[1]
            features["fire_station"] = i
            tagged[i] = {"kind": "fire_station", "prio": 100, "name": FIRE_STATION_NAME, "signs": []}
            log(f"no fire station in OSM: using building {i} ({areas[i]:.0f} m², on a major road)")
    feature_title = {"police": "POLÍCIA", "hospital": "HOSPITAL", "fire_station": "BOMBEIROS"}

    for i, e in tagged.items():
        b = buildings[i]
        b["kind"] = e["kind"]
        if e["name"]:
            b["name"] = e["name"]
        if e["signs"]:
            b["signs"] = e["signs"][:2]
        f, _ = front(i, major_only=(e["kind"] == "fire_station"))
        if f:
            b["front"] = f
    for i, kind in compound.items():
        buildings[i]["kind"] = kind
        buildings[i]["compound"] = True    # shares the look, but no tower / signs of its own
    for kind, i in features.items():
        b = buildings[i]
        b["kind"] = kind
        b["feature"] = kind
        b["title"] = feature_title[kind]
        log(f"featured {kind}: building {i} '{b.get('name', '')}' {areas[i]:.0f} m²")

    # ---- street names onto our road axes ----------------------------------------
    named = []
    for t, w in osm["ways"]:
        if "highway" in t and t.get("name"):
            named.append((t["name"], G(w)))
    n_named = 0
    for r in roads:
        p = np.array([[q[0], q[2]] for q in r["points"]])
        seg = np.linalg.norm(np.diff(p, axis=0), axis=1)
        samples = [p[0]]
        for a, b, ln in zip(p[:-1], p[1:], seg):
            for k in range(1, max(1, int(ln / 3.0)) + 1):
                samples.append(a + (b - a) * k / max(1, int(ln / 3.0)))
        samples = np.array(samples)
        best = (0.0, None)
        for name, line in named:
            d = np.full(len(samples), np.inf)
            for a, b in zip(line[:-1], line[1:]):
                ab = b - a
                t = np.clip(((samples - a) @ ab) / max(ab @ ab, 1e-9), 0, 1)
                d = np.minimum(d, np.linalg.norm(a + t[:, None] * ab - samples, axis=1))
            frac = float(np.mean(d <= STREET_MATCH_DIST))
            if frac > best[0]:
                best = (frac, name)
        if best[0] >= 0.5:
            r["name"] = best[1]
            n_named += 1
    log(f"street names on {n_named} of {len(roads)} road axes ({len(named)} named OSM ways)")

    # ---- areas and points ---------------------------------------------------------
    road_disks = obstacle_disks(roads, buildings)    # roads + sidewalks + margin, house walls
    areas_out, points, places = [], [], []
    for t, w in osm["ways"]:
        if len(w) < 4:
            continue
        g = G(w)
        if np.linalg.norm(g[0] - g[-1]) < 0.5:
            g = g[:-1]
        c = g.mean(0)
        if not on_map(c):
            continue
        le = t.get("leisure")
        kind = None
        if le == "stadium":
            kind = "stadium"
        elif le == "pitch":
            kind = "pitch"
        elif le == "swimming_pool":
            kind = "pool"
        elif le in ("common", "park", "garden") or t.get("place") == "square" \
                or (t.get("amenity") == "marketplace" and "building" not in t) \
                or (t.get("highway") == "pedestrian" and t.get("area") == "yes"):
            kind = "plaza"
        if not kind:
            continue
        if poly_area(g) < 0:
            g = g[::-1]
        a = {"kind": kind, "polygon": _pts(g)}
        if t.get("name"):
            a["name"] = t["name"]
        if kind == "pitch":
            centre, size, ang = min_area_rect(g)
            # (the stadium's own pitch is left alone: the stadium is built round it)
            centre, size, cut = (fit_pitch(centre, size, ang, without_houses_on(road_disks, buildings, centre, size, ang))
                                 if size[0] < 90 else (centre, size, 0.0))
            if cut > 0.5:
                log(f"landmarks: pitch at ({centre[0]:.0f}, {centre[1]:.0f}) cut back {cut:.0f} m² to clear the roads")
                if size[1] > size[0]:
                    size = size[::-1]
                    ang += math.pi / 2
                ax = np.array([math.cos(ang), math.sin(ang)]) * size[0] / 2
                ay = np.array([-math.sin(ang), math.cos(ang)]) * size[1] / 2
                a["polygon"] = _pts(np.array([centre - ax - ay, centre + ax - ay, centre + ax + ay, centre - ax + ay]))
            a.update(sport=t.get("sport", ""), center=[_r(centre[0]), _r(centre[1])],
                     size=[_r(size[0]), _r(size[1])], angle=_r(ang, 4))
            if size[1] < 8 or size[0] < 12:
                continue
        areas_out.append(a)
    for t, p in osm["pois"]:
        g = G(p[None])[0]
        kind = None
        if t.get("historic") in ("monument", "memorial"):
            kind = "statue" if t.get("subject:wikidata") == "Q302" else "obelisk"
        elif t.get("amenity") == "fuel":
            kind = "fuel"
        if kind and on_map(g):
            pt = {"kind": kind, "pos": [_r(g[0]), _r(g[1])]}
            if t.get("name"):
                pt["name"] = t["name"]
            points.append(pt)
        if t.get("name") and (t.get("place") in ("suburb", "neighbourhood", "quarter", "village",
                                                 "hamlet", "locality", "town")
                              or t.get("natural") in ("peak", "volcano")):
            places.append({"name": t["name"], "pos": [_r(g[0]), _r(g[1])],
                           "type": t.get("place") or t.get("natural")})
    log(f"landmarks: {len(areas_out)} areas ({', '.join(sorted(set(a['kind'] for a in areas_out)))}), "
        f"{len(points)} points, {len(places)} places, {len(tagged)} tagged buildings")
    return {"areas": areas_out, "points": points, "places": places}
