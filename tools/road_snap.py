"""Close the gaps at road ends: a road that stops a few metres short of the road it meets (the
exports draw streets in pieces, and the junction trimming leaves ends hanging) is carried on to
touch it, so the road surface joins up and traffic finds the junction instead of turning round.

An end is extended to the nearest point of another road when:
  - that point is within MAX_GAP metres (but further than TOUCH: already touching),
  - the road's own direction at the end points roughly at it (within MAX_ANGLE), or the gap is
    short enough (SHORT) that any direction is a junction,
  - the new piece crosses no building.
Ends with nothing in reach are real dead ends and stay.

Usable on its own (python tools/road_snap.py data/espargos) or from convert_maps.py (snap()).
"""
import json
import math
import sys
from pathlib import Path

import numpy as np
import shapely
from shapely.geometry import LineString, Point, Polygon

MAX_GAP = 25.0
TOUCH = 0.3
SHORT = 7.0
MAX_ANGLE = 55.0


def snap(roads, buildings, height_at=None, log=print):
    lines = [LineString([(p[0], p[2]) for p in r["points"]]) for r in roads]
    tree = shapely.STRtree(lines)
    blds = [Polygon(b["footprint"]) for b in buildings if len(b.get("footprint", [])) >= 3]
    btree = shapely.STRtree(blds) if blds else None
    fixed, skipped_bld = 0, 0
    lengths = []
    for i, r in enumerate(roads):
        pts = r["points"]
        if len(pts) < 2:
            continue
        for end in (0, -1):
            e = pts[end]
            prev = pts[1] if end == 0 else pts[-2]
            p = Point(e[0], e[2])
            out = np.array([e[0] - prev[0], e[2] - prev[2]])
            if np.linalg.norm(out) < 1e-6:
                continue
            out /= np.linalg.norm(out)
            best = None
            for j in tree.query(p.buffer(MAX_GAP)):
                if j == i:
                    continue
                d = lines[j].distance(p)
                if d <= TOUCH:
                    best = None
                    break               # already joined
                if d > MAX_GAP:
                    continue
                q = lines[j].interpolate(lines[j].project(p))
                v = np.array([q.x - p.x, q.y - p.y]) / max(d, 1e-6)
                ang = math.degrees(math.acos(max(-1.0, min(1.0, float(v @ out)))))
                if d > SHORT and ang > MAX_ANGLE:
                    continue
                if best is None or d < best[0]:
                    best = (d, j, q)
            if best is None:
                continue
            d, j, q = best
            seg = LineString([(p.x, p.y), (q.x, q.y)])
            if btree is not None and any(blds[k].intersects(seg) for k in btree.query(seg)):
                skipped_bld += 1
                continue
            # height: on the other road's line at that point
            tp = roads[j]["points"]
            s = lines[j].project(q)
            acc = 0.0
            y = tp[0][1]
            for a, b in zip(tp, tp[1:]):
                L = math.dist((a[0], a[2]), (b[0], b[2]))
                if acc + L >= s:
                    t = (s - acc) / max(L, 1e-6)
                    y = a[1] + (b[1] - a[1]) * t
                    break
                acc += L
            if height_at is not None:
                y = height_at(q.x, q.y)
            new = [round(q.x, 3), round(float(y), 3), round(q.y, 3)]
            if end == 0:
                pts.insert(0, new)
            else:
                pts.append(new)
            lines[i] = LineString([(pp[0], pp[2]) for pp in pts])
            fixed += 1
            lengths.append(d)
    if lengths:
        log(f"road ends joined up: {fixed} (gaps {min(lengths):.1f}-{max(lengths):.1f} m, median {np.median(lengths):.1f}); "
            f"{skipped_bld} left open (a building in the way)")
    else:
        log("road ends joined up: none needed")
    return fixed


def main():
    d = Path(sys.argv[1] if len(sys.argv) > 1 else "data/espargos")
    roads = json.loads((d / "roads.json").read_text())
    buildings = json.loads((d / "buildings.json").read_text())
    snap(roads, buildings, log=lambda *a: print("[road_snap]", *a))
    (d / "roads.json").write_text(json.dumps(roads, ensure_ascii=False, separators=(",", ":")))


if __name__ == "__main__":
    main()
