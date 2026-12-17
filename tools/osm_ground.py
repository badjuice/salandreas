"""OpenStreetMap ground, run by convert_maps.py once the terrain is final:

  - the airport (Aeroporto Internacional Amílcar Cabral): runway, taxiways and apron levelled
    into the terrain and written to airport.json (centre lines, widths, outlines, holding
    points, stands, the aerodrome outline) for the world builder, the minimap and the paved-grip
    mask. Buildings, trees and roads on them are removed (the exports have no runway: a road
    or a house could stand on it).
  - land cover from OSM areas, as two RGBA masks on the heightmap grid for the terrain shader:
      landcover_a.png  R sand · G scrub, groves · B bare rock, scree · A quarry, landfill
      landcover_b.png  R salt pans · G farmland, nurseries · B wetland, pools · A shingle

OSM data (c) OpenStreetMap contributors, ODbL.
"""
import math
import xml.etree.ElementTree as ET

import numpy as np
import shapely
from shapely.geometry import LineString, MultiPolygon, Polygon
from shapely.ops import polygonize, unary_union

RUNWAY_WIDTH = 45.0      # m, when OSM has no width tag
TAXIWAY_WIDTH = 23.0     # m: code E (Sal takes wide-bodies)
RUNWAY_FLAT = 20.0       # m beyond the runway edge held exactly level (shoulders, lights)
RUNWAY_FADE = 70.0       # m over which the graded strip blends back into the ground
RUNWAY_SIGMA = 250.0     # m: the runway's long profile follows the ground this smoothly
TAXIWAY_FLAT = 6.0
TAXIWAY_FADE = 30.0
TAXIWAY_SIGMA = 60.0
APRON_FADE = 30.0
CLEAR_RUNWAY = 60.0      # m from the runway edge kept free of buildings, trees and roads
CLEAR_PAVED = 4.0        # the same round taxiways and the apron

# land cover: (mask, channel) by tag
COVER = {
    ("natural", "sand"): ("a", 0), ("natural", "dune"): ("a", 0),
    ("natural", "scrub"): ("a", 1), ("natural", "heath"): ("a", 1), ("natural", "grassland"): ("a", 1),
    ("natural", "wood"): ("a", 1), ("landuse", "forest"): ("a", 1), ("landuse", "meadow"): ("a", 1),
    ("natural", "bare_rock"): ("a", 2), ("natural", "scree"): ("a", 2),
    ("landuse", "quarry"): ("a", 3), ("landuse", "landfill"): ("a", 3), ("landuse", "brownfield"): ("a", 3),
    ("landuse", "salt_pond"): ("b", 0),
    ("landuse", "farmland"): ("b", 1), ("landuse", "orchard"): ("b", 1), ("landuse", "plant_nursery"): ("b", 1),
    ("landuse", "greenhouse_horticulture"): ("b", 1), ("landuse", "allotments"): ("b", 1),
    ("natural", "wetland"): ("b", 2), ("natural", "water"): ("b", 2),
    ("natural", "shingle"): ("b", 3),
}
COVER_NAMES = {("a", 0): "sand", ("a", 1): "scrub", ("a", 2): "bare rock", ("a", 3): "quarry",
               ("b", 0): "salt pan", ("b", 1): "farmland", ("b", 2): "wetland", ("b", 3): "shingle"}


def parse(path):
    """Nodes, ways and multipolygon relations, projected like osm_landmarks.parse_osm (same
    lat0 / lon0, so the same alignment applies)."""
    root = ET.parse(path).getroot()
    b = root.find("bounds")
    lat0 = (float(b.get("minlat")) + float(b.get("maxlat"))) / 2
    lon0 = (float(b.get("minlon")) + float(b.get("maxlon"))) / 2
    kx = 111320.0 * math.cos(math.radians(lat0))
    ky = 110574.0
    nodes, node_tags, ways, rels = {}, [], {}, []
    for el in root:
        tags = {x.get("k"): x.get("v") for x in el.findall("tag")}
        if el.tag == "node":
            p = ((float(el.get("lon")) - lon0) * kx, (float(el.get("lat")) - lat0) * ky)
            nodes[el.get("id")] = p
            if tags:
                node_tags.append((el.get("id"), tags))
        elif el.tag == "way":
            ways[el.get("id")] = (tags, [nd.get("ref") for nd in el.findall("nd")])
        elif el.tag == "relation" and tags.get("type") == "multipolygon":
            rels.append((tags, [(m.get("type"), m.get("ref"), m.get("role")) for m in el.findall("member")]))

    def coords(refs):
        return np.array([nodes[r] for r in refs if r in nodes]).reshape(-1, 2)

    return nodes, node_tags, ways, rels, coords


def _areas(ways, rels, coords, xf, want):
    """(tags, shapely polygon in Godot XZ) for every closed way and multipolygon whose tags pass
    want(tags)."""
    out = []
    for tags, refs in ways.values():
        if want(tags) and len(refs) >= 4 and refs[0] == refs[-1]:
            pts = coords(refs)
            if len(pts) >= 4:
                poly = Polygon(xf(pts)).buffer(0)
                if not poly.is_empty:
                    out.append((tags, poly))
    for tags, members in rels:
        if not want(tags):
            continue
        outer, inner = [], []
        for typ, ref, role in members:
            if typ != "way" or ref not in ways:
                continue
            pts = coords(ways[ref][1])
            if len(pts) >= 2:
                (inner if role == "inner" else outer).append(LineString(xf(pts)))
        if not outer:
            continue
        o = unary_union(list(polygonize(unary_union(outer))))
        if inner:
            o = o.difference(unary_union(list(polygonize(unary_union(inner)))))
        if not o.is_empty:
            out.append((tags, o.buffer(0)))
    return out


def _polys(g):
    if g.is_empty:
        return []
    if isinstance(g, Polygon):
        return [g]
    if isinstance(g, MultiPolygon):
        return list(g.geoms)
    return [p for p in getattr(g, "geoms", []) if isinstance(p, Polygon)]


def _raster(shape, ox, oz, step, polys):
    """0/1 float mask of the polygons (holes cut out) on the heightmap grid."""
    from PIL import Image, ImageDraw
    rows, cols = shape
    img = Image.new("L", (cols, rows), 0)
    dr = ImageDraw.Draw(img)
    for g in polys:
        for p in _polys(g):
            px = lambda cs: [((x - ox) / step, (z - oz) / step) for x, z in cs]
            dr.polygon(px(p.exterior.coords), fill=255)
            for h in p.interiors:
                dr.polygon(px(h.coords), fill=0)
    return np.asarray(img, dtype=np.float32) / 255.0


def _smooth(v, sigma_samples):
    if sigma_samples < 0.5 or len(v) < 3:
        return v
    r = int(3 * sigma_samples)
    k = np.exp(-0.5 * (np.arange(-r, r + 1) / sigma_samples) ** 2)
    k /= k.sum()
    pad = np.concatenate([np.full(r, v[0]), v, np.full(r, v[-1])])
    return np.convolve(pad, k, mode="valid")


def _cells(hm, ox, oz, step, bounds):
    """Row / column index arrays and world points of the grid cells inside bounds (x0, z0, x1, z1)."""
    rows, cols = hm.shape
    c0 = max(0, int((bounds[0] - ox) / step)); c1 = min(cols - 1, int((bounds[2] - ox) / step) + 1)
    r0 = max(0, int((bounds[1] - oz) / step)); r1 = min(rows - 1, int((bounds[3] - oz) / step) + 1)
    if c1 <= c0 or r1 <= r0:
        return None
    rr, cc = np.mgrid[r0:r1 + 1, c0:c1 + 1]
    rr, cc = rr.ravel(), cc.ravel()
    return rr, cc, shapely.points(ox + cc * step, oz + rr * step)


def _level_line(hm, ox, oz, step, h_at, line, half, flat, fade, sigma):
    """Levels the ground along a centre line: flat across, its long profile the ground's own
    smoothed with sigma (m); fully level out to half + flat, blending back over fade."""
    reach = half + flat + fade
    cells = _cells(hm, ox, oz, step, line.buffer(reach).bounds)
    if cells is None:
        return
    rr, cc, pts = cells
    d = shapely.distance(line, pts)
    m = d < reach
    rr, cc, pts, d = rr[m], cc[m], pts[m], d[m]
    s = shapely.line_locate_point(line, pts)
    n = max(2, int(line.length / 4.0) + 1)
    sk = np.linspace(0.0, line.length, n)
    prof = []
    for t in sk:
        p = line.interpolate(t)
        q = line.interpolate(min(line.length, t + 1.0))
        tx, tz = q.x - p.x, q.y - p.y
        ln = math.hypot(tx, tz) or 1.0
        nx, nz = -tz / ln, tx / ln
        prof.append(np.mean([h_at(p.x + nx * o, p.y + nz * o) for o in np.linspace(-half, half, 5)]))
    prof = _smooth(np.array(prof), sigma / 4.0)
    target = np.interp(s, sk, prof)
    w = 1.0 - np.clip((d - half - flat) / fade, 0.0, 1.0)
    w = w * w * (3 - 2 * w)
    hm[rr, cc] = hm[rr, cc] * (1 - w) + target * w


def _level_poly(hm, ox, oz, step, poly, fade):
    """Levels an apron to the plane that fits the ground under it, blending out over fade."""
    cells = _cells(hm, ox, oz, step, poly.buffer(fade).bounds)
    if cells is None:
        return
    rr, cc, pts = cells
    d = shapely.distance(poly, pts)
    inside = d <= 0.0
    if inside.sum() < 10:
        return
    x, z, h = ox + cc[inside] * step, oz + rr[inside] * step, hm[rr[inside], cc[inside]]
    A = np.c_[x, z, np.ones_like(x)]
    coef, *_ = np.linalg.lstsq(A, h, rcond=None)
    m = d < fade
    rr, cc, d = rr[m], cc[m], d[m]
    target = coef[0] * (ox + cc * step) + coef[1] * (oz + rr * step) + coef[2]
    w = 1.0 - np.clip((d - 3.0) / (fade - 3.0), 0.0, 1.0)
    w = w * w * (3 - 2 * w)
    hm[rr, cc] = hm[rr, cc] * (1 - w) + target * w


def _width(tags, default):
    try:
        return float(str(tags.get("width", "")).split()[0].replace(",", "."))
    except (ValueError, IndexError):
        return default


def _r(v):
    return round(float(v), 2)


def _line_out(g):
    return [[_r(x), _r(z)] for x, z in g.coords]


def _clip_to_land(line, coast, ox, oz, step, margin):
    """The longest stretch of a line that stays `margin` metres clear of the coast mask (the
    sea and beach the coast step puts round the map: a runway running off the map's edge would
    otherwise end in the sea), or None when under 30 m is left."""
    rows, cols = coast.shape
    n = max(2, int(line.length / 4.0) + 1)
    sk = np.linspace(0.0, line.length, n)
    pts = [line.interpolate(t) for t in sk]
    c = np.clip(((np.array([p.x for p in pts]) - ox) / step).round().astype(int), 0, cols - 1)
    r = np.clip(((np.array([p.y for p in pts]) - oz) / step).round().astype(int), 0, rows - 1)
    bad = coast[r, c] > 0.5
    k = int(math.ceil(margin / (sk[1] - sk[0])))
    if bad.any() and k > 0:
        bad = np.convolve(bad.astype(int), np.ones(2 * k + 1, int), mode="same") > 0
    best, start = (0, 0), None
    for i, b in enumerate(list(bad) + [True]):
        if not b and start is None:
            start = i
        elif b and start is not None:
            if i - start > best[1] - best[0]:
                best = (start, i)
            start = None
    if best[1] - best[0] < 2 or sk[best[1] - 1] - sk[best[0]] < 30.0:
        return None
    from shapely.ops import substring
    return substring(line, sk[best[0]], sk[best[1] - 1])


def apply(osm_path, align, to_godot, hm, ox, oz, step, buildings, trees, roads, h_grid, log, coast=None):
    """align: (R, T) from osm_landmarks (OSM local metres -> topo frame). Mutates hm, buildings,
    trees and roads; returns (airport dict or None, landcover_a, landcover_b) - the masks are
    (rows, cols, 4) float arrays."""
    R, T = align
    nodes, node_tags, ways, rels, coords = parse(osm_path)

    def xf(p):
        return to_godot(np.asarray(p) @ R.T + T)

    rows, cols = hm.shape
    bbox = shapely.box(ox, oz, ox + (cols - 1) * step, oz + (rows - 1) * step)
    h_at = lambda x, z: float(h_grid(hm, ox, oz, x, z))

    # --- land cover --------------------------------------------------------------------------
    masks = {"a": np.zeros((rows, cols, 4), np.float32), "b": np.zeros((rows, cols, 4), np.float32)}
    by = {}
    for tags, poly in _areas(ways, rels, coords, xf, lambda t: any((k, t.get(k)) in COVER for k in ("natural", "landuse"))):
        key = next(COVER[(k, tags.get(k))] for k in ("natural", "landuse") if (k, tags.get(k)) in COVER)
        poly = poly.intersection(bbox)
        if not poly.is_empty:
            by.setdefault(key, []).append(poly)
    for key, polys in by.items():
        masks[key[0]][..., key[1]] = np.maximum(masks[key[0]][..., key[1]], _raster(hm.shape, ox, oz, step, polys))
        area = sum(p.area for p in polys)
        log(f"land cover: {COVER_NAMES[key]}: {len(polys)} areas, {area / 1e4:.1f} ha on the map")

    # --- the airport -------------------------------------------------------------------------
    rw, tw, aprons, stands = [], [], [], []
    for wid, (tags, refs) in ways.items():
        a = tags.get("aeroway")
        if a in ("runway", "taxiway", "parking_position"):
            pts = coords(refs)
            if len(pts) < 2:
                continue
            g = LineString(xf(pts))
            if not g.intersects(bbox):
                continue
            if a == "runway":
                rw.append({"ref": tags.get("ref", ""), "width": _width(tags, RUNWAY_WIDTH), "line": g,
                           "surface": tags.get("surface", "asphalt")})
            elif a == "taxiway":
                tw.append({"ref": tags.get("ref", ""), "width": _width(tags, TAXIWAY_WIDTH), "line": g})
            else:
                stands.append({"ref": tags.get("ref", ""), "line": g})
    aprons = [p for _t, p in _areas(ways, rels, coords, xf, lambda t: t.get("aeroway") == "apron")]
    aerodromes = [(t, p) for t, p in _areas(ways, rels, coords, xf, lambda t: t.get("aeroway") == "aerodrome")]
    terminals = [p for _t, p in _areas(ways, rels, coords, xf, lambda t: t.get("aeroway") == "terminal")]
    # off the map's edge the coast step has made sea: the pavement stops short of it
    if coast is not None:
        for lst, margin, what in ((rw, 80.0, "runway"), (tw, 30.0, "taxiway")):
            kept = []
            for e in lst:
                full = e["line"].length
                g = _clip_to_land(e["line"], coast, ox, oz, step, margin)
                if g is None:
                    log(f"airport: {what} {e.get('ref', '')} dropped (off the map)")
                    continue
                if g.length < full - 1.0:
                    log(f"airport: {what} {e.get('ref', '')} cut to {g.length:.0f} of {full:.0f} m at the map's edge")
                e["line"] = g
                kept.append(e)
            lst[:] = kept
        aprons = [a for a in aprons if _raster(hm.shape, ox, oz, step, [a]).astype(bool).sum() > 0
                  and coast[_raster(hm.shape, ox, oz, step, [a]).astype(bool)].mean() < 0.1]
    if not rw:
        log("airport: no runway on the map")
        return None, masks["a"], masks["b"]
    ad_tags, ad_poly = max(aerodromes, key=lambda tp: tp[1].area) if aerodromes else ({}, None)

    # level: taxiways, then the apron, then the runway (each later one wins where they meet)
    for t in tw:
        _level_line(hm, ox, oz, step, h_at, t["line"], t["width"] / 2, TAXIWAY_FLAT, TAXIWAY_FADE, TAXIWAY_SIGMA)
    for p in aprons:
        _level_poly(hm, ox, oz, step, p, APRON_FADE)
    for r in rw:
        _level_line(hm, ox, oz, step, h_at, r["line"], r["width"] / 2, RUNWAY_FLAT, RUNWAY_FADE, RUNWAY_SIGMA)
    # taxiway ends that meet the runway: level again so they run onto it without a step
    for t in tw:
        _level_line(hm, ox, oz, step, h_at, t["line"], t["width"] / 2, 0.0, 12.0, TAXIWAY_SIGMA)
    for r in rw:
        _level_line(hm, ox, oz, step, h_at, r["line"], r["width"] / 2, RUNWAY_FLAT, 8.0, RUNWAY_SIGMA)

    runway_shapes = [r["line"].buffer(r["width"] / 2, cap_style="flat", join_style="mitre") for r in rw]
    taxi_shapes = [t["line"].buffer(t["width"] / 2, cap_style="round", join_style="round") for t in tw]
    paved = unary_union(runway_shapes + taxi_shapes + aprons)
    keep_clear = unary_union([r["line"].buffer(r["width"] / 2 + CLEAR_RUNWAY, cap_style="flat") for r in rw]
                             + [paved.buffer(CLEAR_PAVED)])
    # nothing stands or grows on the airside pavement and the runway strip
    terminal_u = unary_union(terminals) if terminals else None

    def blocked(x, z):
        p = shapely.Point(x, z)
        return keep_clear.contains(p) and not (terminal_u is not None and terminal_u.buffer(5).contains(p))
    nb = len(buildings)
    buildings[:] = [b for b in buildings if not blocked(*np.mean(np.array(b["footprint"]), axis=0))]
    for i, b in enumerate(buildings):
        b["id"] = i
    nt = len(trees)
    trees[:] = [t for t in trees if not blocked(t["pos"][0], t["pos"][2])]
    cut = 0
    kept_roads = []
    for rd in roads:
        run = []
        for p in rd["points"]:
            if blocked(p[0], p[2]):
                cut += 1
                if len(run) >= 2:
                    kept_roads.append({**rd, "points": run})
                run = []
            else:
                run.append(p)
        if len(run) >= 2:
            kept_roads.append({**rd, "points": run})
    roads[:] = kept_roads
    for i, rd in enumerate(roads):
        rd["id"] = i              # the game looks roads up by id = index
    log(f"airport: removed {nb - len(buildings)} buildings, {nt - len(trees)} trees and {cut} road points on the "
        f"runway strip and the pavement")

    # everything left now sits on the new ground
    for b in buildings:
        g = np.array(b["footprint"])
        gh = h_grid(hm, ox, oz, g[:, 0], g[:, 1])
        b["base"], b["top_ground"] = round(float(gh.min()), 3), round(float(gh.max()), 3)
    for t in trees:
        t["pos"][1] = round(h_at(t["pos"][0], t["pos"][2]), 3)
    for rd in roads:
        for p in rd["points"]:
            p[1] = round(h_at(p[0], p[2]), 3)

    def tangent_at(lines, p):
        best = min(lines, key=lambda ln: ln.distance(p))
        s = best.project(p)
        a, b = best.interpolate(max(0.0, s - 2.0)), best.interpolate(min(best.length, s + 2.0))
        d = np.array([b.x - a.x, b.y - a.y])
        return d / (np.linalg.norm(d) or 1.0), best.distance(p)

    holding = []
    for nid, tags in node_tags:
        if tags.get("aeroway") != "holding_position":
            continue
        p = shapely.Point(xf(np.array([nodes[nid]]))[0])
        if not bbox.contains(p) or not tw:
            continue
        d, dist = tangent_at([t["line"] for t in tw], p)
        if dist < 15.0:
            holding.append({"pos": [_r(p.x), _r(p.y)], "dir": [_r(d[0]), _r(d[1])]})
    out = {
        "name": ad_tags.get("name", "Aeroporto Internacional Amílcar Cabral"),
        "iata": ad_tags.get("iata", "SID"),
        "aerodrome": [[_r(x), _r(z)] for x, z in max(_polys(ad_poly.intersection(bbox)), key=lambda q: q.area).exterior.coords]
                     if ad_poly is not None and _polys(ad_poly.intersection(bbox)) else [],
        "runways": [{"ref": r["ref"], "width": r["width"], "surface": r["surface"], "line": _line_out(r["line"])} for r in rw],
        "taxiways": [{"ref": t["ref"], "width": t["width"], "line": _line_out(t["line"])} for t in tw],
        "aprons": [[[_r(x), _r(z)] for x, z in p.exterior.coords] for a in aprons for p in _polys(a)],
        "stands": [{"ref": s["ref"], "line": _line_out(s["line"])} for s in stands],
        "holding": holding,
        # each piece on its own (their union would close rings round the grass between them)
        "paved": [[[_r(x), _r(z)] for x, z in p.simplify(0.5).exterior.coords]
                  for g in runway_shapes + taxi_shapes + aprons for p in _polys(g.intersection(bbox))],
    }
    L = sum(r["line"].length for r in rw)
    ends = [(h_at(*r["line"].coords[0]), h_at(*r["line"].coords[-1])) for r in rw]
    log(f"airport: {len(rw)} runway ({L:.0f} m, ends at {', '.join(f'{a:.1f}/{b:.1f} m' for a, b in ends)}), "
        f"{len(tw)} taxiways, {len(aprons)} apron, {len(stands)} stands, {len(holding)} holding points; "
        f"{paved.area / 1e4:.1f} ha paved")
    return out, masks["a"], masks["b"]


def write_rgba(path, m):
    from PIL import Image, ImageFilter
    img = Image.fromarray((np.clip(m, 0, 1) * 255).astype(np.uint8), "RGBA")
    # soften each channel (a merged filter would blur alpha into the colours)
    chans = [c.filter(ImageFilter.GaussianBlur(1.5)) for c in img.split()]
    Image.merge("RGBA", chans).save(path)
