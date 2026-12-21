"""Roads across the gaps between exports, from OpenStreetMap.

The exports don't cover everything inside the map (the 3 km of desert between the town and
Pedra de Lume is made-up ground), so a road leaving one export just stopped at its frame. Here
every OSM highway is cut to the stretches over made-up ground (the converter's fake mask) and
those stretches become game roads, so the real road to Pedra de Lume is there, joining the
export roads at the frame edges (road_snap and the seam stitching do the last metres).

Classes: trunk/primary/secondary = major, tertiary/unclassified/residential = minor,
track = an unclassified dirt road (SPARSE width). Footways, service roads and paths are left out.
"""
import numpy as np

import osm_landmarks

CLASSES = {"trunk": "major", "primary": "major", "secondary": "major",
           "tertiary": "minor", "unclassified": "minor", "residential": "minor",
           "track": "unknown"}
SAMPLE = 4.0          # m between the points of a new road
MIN_LENGTH = 60.0     # shorter stretches over made-up ground are dropped
OVERLAP = 14.0        # m: a stretch this close to an export road is that road, not a new one
INTO_REAL = 30.0      # m: stretches reach this far onto real ground, to meet the export's road


def _resample(g, step):
    seg = np.linalg.norm(np.diff(g, axis=0), axis=1)
    s = np.r_[0.0, np.cumsum(seg)]
    if s[-1] < step:
        return g
    t = np.arange(0.0, s[-1], step)
    return np.stack([np.interp(t, s, g[:, 0]), np.interp(t, s, g[:, 1])], axis=1)


def apply(osm_path, to_game, fake, ox, oz, step, h_at, roads, widths, sparse_width, log=print):
    """Appends road dicts (same shape as the converter's) to roads; returns how many."""
    osm = osm_landmarks.parse_osm(osm_path)
    rows, cols = fake.shape
    # real ground within INTO_REAL of made-up ground also counts, so a stretch reaches the
    # export road it continues
    grow = int(round(INTO_REAL / step))
    near_fake = fake.copy()
    for _ in range(grow):
        g = near_fake.copy()
        g[1:] |= near_fake[:-1]
        g[:-1] |= near_fake[1:]
        g[:, 1:] |= near_fake[:, :-1]
        g[:, :-1] |= near_fake[:, 1:]
        near_fake = g
    ex = [np.array([(p[0], p[2]) for p in r["points"]]) for r in roads]
    ex_pts = np.concatenate([_resample(e, 6.0) for e in ex if len(e) >= 2]) if ex else np.zeros((0, 2))
    added, metres = 0, 0.0
    by_cls = {}
    for tags, pts in osm["ways"]:
        cls = CLASSES.get(tags.get("highway", ""))
        if cls is None or len(pts) < 2:
            continue
        g = _resample(np.asarray(to_game(np.asarray(pts, np.float64)), np.float64), SAMPLE)
        c = np.round((g[:, 0] - ox) / step).astype(int)
        r = np.round((g[:, 1] - oz) / step).astype(int)
        inside = (c >= 0) & (c < cols) & (r >= 0) & (r < rows)
        keep = np.zeros(len(g), bool)
        keep[inside] = near_fake[r[inside], c[inside]]
        # ...and not on top of an export road
        if len(ex_pts) and keep.any():
            for k in np.where(keep)[0]:
                if np.min(np.sum((ex_pts - g[k]) ** 2, axis=1)) < OVERLAP ** 2 and not fake[r[k], c[k]]:
                    keep[k] = False
        # runs of kept points
        k = 0
        while k < len(g):
            if not keep[k]:
                k += 1
                continue
            j = k
            while j < len(g) and keep[j]:
                j += 1
            run = g[k:j]
            k = j
            if len(run) < 2:
                continue
            length = float(np.linalg.norm(np.diff(run, axis=0), axis=1).sum())
            if length < MIN_LENGTH:
                continue
            width = widths[cls] if cls != "unknown" else sparse_width
            hy = h_at(run[:, 0], run[:, 1])
            roads.append({
                "id": len(roads), "class": cls, "width": round(float(width), 2),
                "sidewalk": False, "sidewalk_width": 0.0, "building_density": 0.0,
                "osm_gap": True,
                "points": [[round(float(x), 3), round(float(y), 3), round(float(z), 3)]
                           for (x, z), y in zip(run, hy)],
            })
            added += 1
            metres += length
            by_cls[cls] = by_cls.get(cls, 0) + 1
    log(f"osm gap roads: {added} stretches, {metres / 1000:.1f} km over ground no export covers {by_cls}")
    return added
