"""Split large building footprints into separate buildings (sections).

The map export (and OpenStreetMap) often draw a whole block or compound as one footprint: the
police compound is a single 4700 m² box. Google Open Buildings (satellite footprints, one per
roof) is used to cut such footprints into the real buildings. Footprints that Open Buildings
doesn't split are cut procedurally along their long side. Sections get varied heights, so a
block reads as several houses.
"""
import csv
import math

import numpy as np
from shapely import wkt
from shapely.geometry import Polygon, box
from shapely.affinity import rotate
from shapely.ops import unary_union
from shapely.validation import make_valid

SECTION_MIN_AREA = 350.0      # only footprints at least this big are split
PIECE_MIN_AREA = 14.0         # drop slivers smaller than this
MIN_CONFIDENCE = 0.65
COVER_MIN = 0.45              # Open Buildings pieces must cover this much of the footprint
PROC_MAX_LEN = 22.0           # procedural split: sections at most this long (m)
ALIGN_MAX_RESIDUAL = 3.0
SEED = 4242


def load(csv_path, lat0, lon0):
    """Footprints (shapely, lon/lat) -> arrays in the OSM local metre projection."""
    kx = 111320.0 * math.cos(math.radians(lat0))
    ky = 110574.0
    out = []
    with open(csv_path) as f:
        r = csv.reader(f)
        next(r)
        for conf, geom in r:
            if float(conf) < MIN_CONFIDENCE:
                continue
            g = wkt.loads(geom)
            polys = [g] if g.geom_type == "Polygon" else list(getattr(g, "geoms", []))
            for p in polys:
                c = np.array(p.exterior.coords)[:-1]
                out.append(np.stack([(c[:, 0] - lon0) * kx, (c[:, 1] - lat0) * ky], axis=1))
    return out


def _pieces(geom):
    geom = make_valid(geom)
    out = []
    for g in ([geom] if geom.geom_type == "Polygon" else list(getattr(geom, "geoms", []))):
        if g.geom_type == "Polygon" and g.area >= PIECE_MIN_AREA:
            g = g.simplify(0.25, preserve_topology=True)
            if g.geom_type == "Polygon" and g.area >= PIECE_MIN_AREA:
                out.append(g)
    return out


def _procedural(P, rng):
    """Cut P across its long axis into pieces at most PROC_MAX_LEN long (jittered cuts)."""
    rect = P.minimum_rotated_rectangle
    c = np.array(rect.exterior.coords)[:4]
    e0, e1 = c[1] - c[0], c[2] - c[1]
    axis = e0 if np.linalg.norm(e0) >= np.linalg.norm(e1) else e1
    length = float(np.linalg.norm(axis))
    k = int(math.ceil(length / PROC_MAX_LEN))
    if k < 2:
        return [P]
    ang = math.degrees(math.atan2(axis[1], axis[0]))
    Pr = rotate(P, -ang, origin=(0, 0))
    x0, y0, x1, y1 = Pr.bounds
    cuts = [x0 + (x1 - x0) * (j + rng.uniform(-0.18, 0.18)) / k for j in range(1, k)]
    xs = [x0 - 1] + cuts + [x1 + 1]
    out = []
    for a, b in zip(xs[:-1], xs[1:]):
        piece = Pr.intersection(box(a, y0 - 1, b, y1 + 1))
        out += [rotate(p, ang, origin=(0, 0)) for p in _pieces(piece)]
    return out


def apply(buildings, polys_local, topo_bc, to_godot, h_at, align, log):
    """Replace large buildings by their sections (in place). polys_local: Open Buildings in
    the OSM local projection; topo_bc: topoexport building centroids (source coords)."""
    rng = np.random.default_rng(SEED)
    ob = []
    if polys_local:
        bc = np.array([p.mean(0) for p in polys_local])
        _s, R, T, resid, n_inl = align(bc, topo_bc)
        log(f"Open Buildings alignment: rotation {math.degrees(math.atan2(R[1, 0], R[0, 0])):.2f}°, "
            f"{n_inl} matched, median residual {resid:.2f} m")
        if resid <= ALIGN_MAX_RESIDUAL and n_inl >= 50:
            ob = [make_valid(Polygon(to_godot(p @ R.T + T))) for p in polys_local]
        else:
            log("WARNING: Open Buildings alignment rejected; procedural sections only")
    ob_c = np.array([[g.centroid.x, g.centroid.y] for g in ob]) if ob else np.zeros((0, 2))
    ob_r = np.array([math.sqrt(g.area) for g in ob]) if ob else np.zeros(0)

    out = []
    groups = []      # (original footprint, indices of its sections in the new list)
    n_split = n_ob = n_proc = 0
    for b in buildings:
        P = make_valid(Polygon(b["footprint"]))
        if P.area < SECTION_MIN_AREA or P.geom_type != "Polygon":
            out.append(b)
            continue
        c = np.array([P.centroid.x, P.centroid.y])
        reach = math.sqrt(P.area) * 1.2
        near = np.where(np.linalg.norm(ob_c - c, axis=1) < reach + ob_r)[0] if len(ob_c) else []
        cand = []
        for i in near:
            g = ob[i]
            if not g.intersects(P):
                continue
            inter = g.intersection(P)
            if inter.area >= 0.5 * g.area and inter.area >= PIECE_MIN_AREA:
                cand.append(inter)
        pieces = []
        taken = None
        for g in sorted(cand, key=lambda g: -g.area):
            if taken is not None:
                g = g.difference(taken)
            got = _pieces(g)
            if got:
                pieces += got
                taken = unary_union([taken] + got) if taken is not None else unary_union(got)
        cover = sum(p.area for p in pieces) / P.area
        if len(pieces) >= 2 and cover >= COVER_MIN:
            # long pieces still get split
            pieces = [q for p in pieces for q in (_procedural(p, rng) if p.area >= SECTION_MIN_AREA * 1.5 else [p])]
            n_ob += 1
        else:
            pieces = _procedural(P, rng)
            if len(pieces) < 2:
                out.append(b)
                continue
            n_proc += 1
        n_split += 1
        groups.append((np.array(b["footprint"]), list(range(len(out), len(out) + len(pieces)))))
        h0 = float(b["height"])
        biggest = max(range(len(pieces)), key=lambda k: pieces[k].area)
        for k, p in enumerate(pieces):
            g = np.array(p.exterior.coords)[:-1]
            area = 0.5 * (np.dot(g[:, 0], np.roll(g[:, 1], 1)) - np.dot(g[:, 1], np.roll(g[:, 0], 1)))
            if area > 0:            # same winding as the converter's footprints
                g = g[::-1]
            gh = h_at(g[:, 0], g[:, 1])
            nb = dict(b)
            for key in ("kind", "name", "signs", "front", "feature", "title"):
                nb.pop(key, None)
            h = h0 if k == biggest else max(3.0, h0 + 3.0 * int(rng.integers(-1, 2)))
            nb.update({
                "height": round(h, 2),
                "base": round(float(gh.min()), 3),
                "top_ground": round(float(gh.max()), 3),
                "footprint": [[round(float(x), 3), round(float(z), 3)] for x, z in g],
                "section_of": b["id"],
            })
            out.append(nb)
    log(f"sections: split {n_split} large footprints ({n_ob} from Open Buildings, {n_proc} procedurally); "
        f"{len(buildings)} -> {len(out)} buildings")
    for k, b in enumerate(out):
        b["id"] = k
    buildings[:] = out
    return groups
