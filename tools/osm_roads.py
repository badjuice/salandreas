"""Road attributes from OpenStreetMap: which way a one-way street runs, lanes, surface, whether
it is painted, roundabouts, zebra crossings. The game's roads come from the topo exports; each
is matched to the OSM way running along it (most of its length within MATCH_DIST, parallel).

Adds to every road dict:
  oneway      0 two-way, 1 one-way in the order of its points, -1 against them
  lanes       lane count from OSM (0: not tagged)
  surface     OSM surface ("" when not tagged)
  markings    True when it gets painted lines (asphalt/concrete and not lane_markings=no;
              untagged: main roads only - the town's side streets are cobbled)
  roundabout  True on a roundabout
  crossings   [[x, z], ...] zebra crossings on it

Standalone (uses meta.json "osm_to_game", written by convert_maps.py, or fits it from the
OSM places in landmarks.json):  python tools/osm_roads.py data/espargos
"""
import json
import math
import sys
from collections import defaultdict
from pathlib import Path

import numpy as np
import shapely
from shapely.geometry import LineString, Point

sys.path.insert(0, str(Path(__file__).parent))
import osm_landmarks  # noqa: E402

MATCH_DIST = 9.0
SAMPLE = 5.0
MIN_SHARE = 0.5
CROSSING_DIST = 8.0
PAINTED = {"asphalt", "paved", "concrete", "concrete:plates"}
ONEWAY_YES = {"yes", "true", "1"}


def apply(osm_path, to_game, roads, log=print):
    osm = osm_landmarks.parse_osm(osm_path)
    ways = []
    for tags, pts in osm["ways"]:
        if "highway" not in tags or len(pts) < 2:
            continue
        g = np.asarray(to_game(pts), np.float64)
        ways.append((tags, LineString(g)))
    if not ways:
        log("osm roads: no highways in the OSM file")
        return
    tree = shapely.STRtree([w[1] for w in ways])
    stats = defaultdict(int)
    for r in roads:
        pts = r["points"]
        line = LineString([(p[0], p[2]) for p in pts])
        votes = defaultdict(lambda: [0, 0.0])     # way -> [samples, direction sum]
        n = max(1, int(line.length / SAMPLE))
        for k in range(n):
            s = (k + 0.5) * line.length / n
            p = line.interpolate(s)
            a = line.interpolate(max(0.0, s - 1.0))
            b = line.interpolate(min(line.length, s + 1.0))
            t = np.array([b.x - a.x, b.y - a.y])
            if np.linalg.norm(t) < 1e-6:
                continue
            t /= np.linalg.norm(t)
            best = None
            for j in tree.query(p.buffer(MATCH_DIST)):
                wl = ways[j][1]
                d = wl.distance(p)
                if d > MATCH_DIST:
                    continue
                u = wl.project(p)
                q0 = wl.interpolate(max(0.0, u - 1.0))
                q1 = wl.interpolate(min(wl.length, u + 1.0))
                wt = np.array([q1.x - q0.x, q1.y - q0.y])
                if np.linalg.norm(wt) < 1e-6:
                    continue
                dot = float(t @ wt) / np.linalg.norm(wt)
                if abs(dot) < 0.8:          # crossing it, not along it
                    continue
                if best is None or d < best[0]:
                    best = (d, j, dot)
            if best:
                votes[best[1]][0] += 1
                votes[best[1]][1] += math.copysign(1.0, best[2])
        r["oneway"], r["lanes"], r["surface"], r["roundabout"] = 0, 0, "", False
        r["crossings"] = []
        lm_no = False
        if votes:
            j, (cnt, dsum) = max(votes.items(), key=lambda kv: kv[1][0])
            if cnt >= MIN_SHARE * n:
                tags = ways[j][0]
                along = 1 if dsum >= 0 else -1
                ow = tags.get("oneway", "")
                rb = tags.get("junction") in ("roundabout", "circular")
                if ow in ONEWAY_YES or (rb and ow != "no"):
                    r["oneway"] = along
                elif ow == "-1":
                    r["oneway"] = -along
                try:
                    r["lanes"] = int(tags.get("lanes", "0").split(";")[0])
                except ValueError:
                    pass
                r["surface"] = tags.get("surface", "")
                r["roundabout"] = rb
                lm_no = tags.get("lane_markings") == "no"
                stats["matched"] += 1
                stats["oneway"] += r["oneway"] != 0
        if r["surface"]:
            r["markings"] = r["surface"] in PAINTED and not lm_no
        else:
            r["markings"] = r["class"] == "major" and not lm_no
        r["markings"] = bool(r["markings"]) and r["class"] != "path" and r["width"] >= 5.0
        stats["painted"] += r["markings"]
    # zebra crossings onto the nearest road
    lines = [LineString([(p[0], p[2]) for p in r["points"]]) for r in roads]
    rtree = shapely.STRtree(lines)
    for tags, pos in osm["pois"]:
        if tags.get("highway") != "crossing" and "crossing" not in tags:
            continue
        g = np.asarray(to_game(np.asarray([pos])), np.float64)[0]
        p = Point(g[0], g[1])
        best = None
        for j in rtree.query(p.buffer(CROSSING_DIST)):
            d = lines[j].distance(p)
            if d <= CROSSING_DIST and (best is None or d < best[0]):
                best = (d, j)
        if best:
            q = lines[best[1]].interpolate(lines[best[1]].project(p))
            roads[best[1]]["crossings"].append([round(q.x, 2), round(q.y, 2)])
            stats["crossings"] += 1
    log(f"osm roads: {stats['matched']}/{len(roads)} roads matched to OSM, {stats['oneway']} one-way, "
        f"{stats['painted']} painted, {stats['crossings']} zebra crossings")


def affine_fn(m):
    m = np.asarray(m, np.float64)
    return lambda pts: np.asarray(pts, np.float64).reshape(-1, 2) @ m[:, :2].T + m[:, 2]


def fit_affine(src, dst):
    """Least-squares 2x3 affine mapping src points to dst points."""
    src, dst = np.asarray(src, np.float64), np.asarray(dst, np.float64)
    A = np.hstack([src, np.ones((len(src), 1))])
    sol, *_ = np.linalg.lstsq(A, dst, rcond=None)
    return sol.T


def main():
    d = Path(sys.argv[1] if len(sys.argv) > 1 else "data/espargos")
    root = Path(__file__).resolve().parent.parent
    meta = json.loads((d / "meta.json").read_text())
    osm_path = root / "data/osm/espargos.osm"
    if "osm_to_game" in meta:
        m = meta["osm_to_game"]
    else:
        # fit from the OSM places the converter placed (landmarks.json keeps their game position)
        osm = osm_landmarks.parse_osm(osm_path)
        by_name = {}
        for tags, pos in osm["pois"]:
            if "place" in tags and tags.get("name"):
                by_name[tags["name"]] = pos
        lm = json.loads((d / "landmarks.json").read_text())
        src, dst = [], []
        for pl in lm.get("places", []):
            if pl["name"] in by_name:
                src.append(by_name[pl["name"]])
                dst.append(pl["pos"])
        if len(src) < 3:
            sys.exit("osm_roads: fewer than 3 OSM places to fit the alignment from")
        # some places were moved by hand after placing (a name onto its hill): drop the worst
        # until the rest agree
        src, dst = np.asarray(src, np.float64), np.asarray(dst, np.float64)
        while True:
            m = fit_affine(src, dst)
            res = np.linalg.norm(affine_fn(m)(src) - dst, axis=1)
            if res.max() < 3.0 or len(src) <= 4:
                break
            keep = np.arange(len(src)) != res.argmax()
            src, dst = src[keep], dst[keep]
        print(f"[osm_roads] alignment fitted from {len(src)} places, residual max {res.max():.2f} m")
        if res.max() > 10.0:
            sys.exit("osm_roads: the places don't agree on an alignment")
    roads = json.loads((d / "roads.json").read_text())
    apply(osm_path, affine_fn(m), roads, log=lambda *a: print("[osm_roads]", *a))
    (d / "roads.json").write_text(json.dumps(roads, ensure_ascii=False, separators=(",", ":")))


if __name__ == "__main__":
    main()
