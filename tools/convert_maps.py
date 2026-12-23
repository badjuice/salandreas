#!/usr/bin/env python3
"""Convert the exported Espargos map data into Godot-friendly files.

Inputs (zips, extracted to a temp dir):
  - topoexport zip(s): 3D GLB (terrain mesh) + binary 2D DXF (footprints, road axes, trees...).
    Several exports of neighbouring areas can be given (--topo A.zip --topo B.zip): each extra one
    is aligned to the first by matching buildings in the overlap and merged (merge_topos)
  - cadmapper zip: ASCII DXF, used only for road classification (major/minor/path)

Outputs in data/espargos/ — all coordinates already in Godot space:
  Godot X = east, Godot Y = up, Godot Z = south. Map centered on (0, 0); lowest ground at y = 0.
  - meta.json, heightmap.bin (float32, row-major [row=z][col=x], 1 m spacing)
  - buildings.json, roads.json, trees.json, green_areas.json, green_mask.png
  - landmarks.json + building kinds/names and street names from OpenStreetMap (osm_landmarks.py)
  - airport.json, landcover_a.png, landcover_b.png: the airport levelled into the terrain and
    OSM land cover (osm_ground.py)
  - rock_mask.png: rugged rock on Morro Curral (mountain.py, which also reshapes the heightmap)
  - coast.json + coast_mask.png: coastline, beaches, ring road and port (coast.py), which also
    reshapes the heightmap and removes what ends up in the sea
  - debug_layout.png (for eyeballing)
  - irregular sea bed (seabed.py)
  - districts.png/json + street names (districts.py, run at the end)

Usage:  tools/.venv/bin/python tools/convert_maps.py [--topo ZIP] [--cad ZIP] [--out DIR]
"""
import argparse
import json
import math
import os
import re
import struct
import sys
import tempfile
import zipfile
from pathlib import Path

import ezdxf
import numpy as np

# ---------------------------------------------------------------- config ----
GRID_STEP = 2.0                 # heightmap spacing (m); source DTM is 30 m, so 2 m loses nothing
SIDEWALK_BUILDINGS_PER_100M = 4.0   # building density along a road that earns sidewalks
SIDEWALK_SEARCH_DIST = 15.0     # how far from the road edge a building counts (m)
MIN_SIDEWALK_ROAD_WIDTH = 5.0   # narrow lanes / paths never get sidewalks
CLASS_MATCH_DIST = 8.0          # max distance to a cadmapper road for class transfer (m)
ALIGN_MAX_RESIDUAL = 5.0        # median error above which cadmapper alignment is rejected (m)
DEFAULT_WIDTH = {"major": 9.0, "minor": 6.5, "path": 3.0, "unknown": 6.0}
SPARSE_ROAD_WIDTH = 5.0         # unclassified roads in sparse areas (dirt tracks on the outskirts)
SIDEWALK_WIDTH = 1.6            # per side (m)
MIN_ROAD_WIDTH = 3.0
CLEARANCE_PERCENTILE = 15       # road may not be wider than this percentile of building clearance
DEFAULT_BUILDING_HEIGHT = 6.0
# ------------------------------------------------------------------------------

# the topoexport zips, relative to the folder holding the repo; the first is the reference
DEFAULT_TOPOS = ["sal-maps/topoexport-5EE561.zip",      # Espargos centre, Morro Curral
                 "sal-maps/topoexport-49FD94.zip",      # west: África 70, Bairro Novo, Palmeira road
                 "sal-maps/topoexport-10AB24.zip",      # north of the centre: Alta Santa Cruz, Hortelã de Cima
                 "sal-maps/topoexport-3A7837.zip",      # north-west, overlaps 10AB24 only
                 "sal-maps/topoexport-EBAEE2.zip",      # added 9 Dec 2026
                 "sal-maps/topoexport-D71F3B.zip",      # added 9 Dec 2026
                 "sal-maps/topoexport-A3F501.zip",      # added 10 Dec 2026
                 "sal-maps/topoexport-D230C5.zip",      # added 10 Dec 2026
                 "sal-maps/topoexport-75B70B.zip",      # added 11 Dec 2026: the hill with the antennas
                 "sal-maps/topoexport-93D6D7.zip",      # added 11 Dec 2026: open ground (few buildings: placed after 75B70B)
                 "sal-maps/topoexport-E9192D.zip",      # added 14 Dec 2026
                 "sal-maps/topoexport-3DA637.zip",      # added 14 Dec 2026
    "sal-maps/topoexport-1A8F06.zip",      # added 15 Dec 2026: south of the airport terminal
    "sal-maps/topoexport-D22BF5.zip",      # added 15 Dec 2026: the airport (12 buildings, no runway in the export)
    "sal-maps/topoexport-DEC86E.zip",      # added 17 Dec 2026
    "sal-maps/topoexport-F3B9D0.zip",      # added 17 Dec 2026
    "sal-maps/topoexport-990593.zip",      # added 18 Dec 2026: Pedra de Lume
    "sal-maps/topoexport-9726F8.zip",      # added 18 Dec 2026: the last of the runway's south end
    "sal-maps/topoexport-5C3903.zip",      # added 21 Dec 2026: Palmeira
    "sal-maps/topoexport-591C97.zip",      # added 22 Dec 2026: east of Pedra de Lume, on the coast
    "sal-maps/topoexport-DFC186.zip",      # added 22 Dec 2026: north of Pedra de Lume, the crater floor
    "sal-maps/topoexport-264F5E.zip",      # added 23 Dec 2026: the crater's north rim
    "sal-maps/topoexport-70B594.zip"]      # added 23 Dec 2026: the crater's west rim
# (topoexport-1DA78E.zip, 21 Dec 2026, is Pedra de Lume again: the same data as 990593, left out)
# Exports too sparse to place on their own (a handful of buildings in open desert): the south-west
# corner found by tools/locate_export.py (roads and buildings cross-correlated with OSM and Open
# Buildings over the whole island) or by tools/locate_dem.py (its ground matched to the Copernicus
# 30 m elevation model: far surer for exports with almost no buildings), as (lat, lon). The
# converter starts there and refines on any Open Buildings footprints round it.
PLACE_HINTS = {"topoexport-DEC86E.zip": (16.72028, -22.95255),    # the runway's south end
               "topoexport-990593.zip": (16.75826, -22.89904),    # Pedra de Lume
               "topoexport-9726F8.zip": (16.71671, -22.95171),    # the last of the runway's south end
               "topoexport-5C3903.zip": (16.75184, -22.98758),    # Palmeira
               "topoexport-591C97.zip": (16.75954, -22.89051),    # DEM 0.93, overlap with 990593 0.85 m RMS
               "topoexport-DFC186.zip": (16.76778, -22.90583),    # DEM 0.995
               "topoexport-264F5E.zip": (16.77222, -22.90389),    # DEM 0.998
               "topoexport-70B594.zip": (16.77389, -22.91056)}    # DEM 0.999
MERGE_MIN_VOTES = 20            # a translation vote this strong...
MERGE_VOTE_RATIO = 2.0          # ...and this much above the runner-up means the exports really overlap
ROOT = Path(__file__).resolve().parent.parent
DESKTOP = ROOT.parent


_T0 = __import__("time").monotonic()


def log(*a):
    print(f"[convert {__import__('time').monotonic() - _T0:6.0f}s]", *a, flush=True)


# ------------------------------------------------------------------ GLB -------
def load_glb(path):
    b = Path(path).read_bytes()
    magic, _ver, _len = struct.unpack("<III", b[:12])
    assert magic == 0x46546C67, "not a GLB"
    off = 12
    js, binchunk = None, None
    while off < len(b):
        clen, ctype = struct.unpack("<II", b[off:off + 8])
        data = b[off + 8: off + 8 + clen]
        if ctype == 0x4E4F534A:
            js = json.loads(data)
        elif ctype == 0x004E4942:
            binchunk = data
        off += 8 + clen
    return js, binchunk


def glb_accessor(js, binchunk, idx):
    acc = js["accessors"][idx]
    bv = js["bufferViews"][acc["bufferView"]]
    comp = {5126: np.float32, 5125: np.uint32, 5123: np.uint16, 5121: np.uint8}[acc["componentType"]]
    ncomp = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[acc["type"]]
    start = bv.get("byteOffset", 0) + acc.get("byteOffset", 0)
    arr = np.frombuffer(binchunk, dtype=comp, count=acc["count"] * ncomp, offset=start)
    return arr.reshape(acc["count"], ncomp) if ncomp > 1 else arr


def glb_ground_triangles(js, binchunk):
    """Return (N,3,3) triangles of the TPX_Ground mesh in source coords (x east, y north, z up)."""
    tris = []
    for mesh in js["meshes"]:
        if not re.fullmatch(r"TPX_Ground(_\d+)?", mesh.get("name", "")):
            continue
        for prim in mesh["primitives"]:
            pos = glb_accessor(js, binchunk, prim["attributes"]["POSITION"]).astype(np.float64)
            if "indices" in prim:
                idx = glb_accessor(js, binchunk, prim["indices"]).astype(np.int64).reshape(-1, 3)
            else:
                idx = np.arange(len(pos)).reshape(-1, 3)
            tris.append(pos[idx])
    if not tris:
        sys.exit("TPX_Ground mesh not found in GLB")
    # make sure the ground node has no transform (we rely on that)
    for n in js["nodes"]:
        if n.get("name", "").startswith("TPX_Ground") and any(k in n for k in ("matrix", "translation", "rotation", "scale")):
            log("WARNING: TPX_Ground node has a transform; ignoring it")
    return np.concatenate(tris)


def rasterize_heightmap(tris, width, height, step, fill=True):
    """Barycentric rasterization of triangles onto a grid in *source* coords.
    Grid cell (r, c) samples source point x = c*step, y = r*step. fill=False leaves NaN where no
    triangle covers the grid (merging several exports)."""
    cols = int(math.floor(width / step)) + 1
    rows = int(math.floor(height / step)) + 1
    hm = np.full((rows, cols), np.nan)
    for t in tris:
        (x0, y0, z0), (x1, y1, z1), (x2, y2, z2) = t
        det = (y1 - y2) * (x0 - x2) + (x2 - x1) * (y0 - y2)
        if abs(det) < 1e-9:
            continue
        cmin = max(0, int(math.ceil(min(x0, x1, x2) / step)))
        cmax = min(cols - 1, int(math.floor(max(x0, x1, x2) / step)))
        rmin = max(0, int(math.ceil(min(y0, y1, y2) / step)))
        rmax = min(rows - 1, int(math.floor(max(y0, y1, y2) / step)))
        if cmin > cmax or rmin > rmax:
            continue
        cs = np.arange(cmin, cmax + 1) * step
        rs = np.arange(rmin, rmax + 1) * step
        X, Y = np.meshgrid(cs, rs)
        l0 = ((y1 - y2) * (X - x2) + (x2 - x1) * (Y - y2)) / det
        l1 = ((y2 - y0) * (X - x2) + (x0 - x2) * (Y - y2)) / det
        l2 = 1.0 - l0 - l1
        inside = (l0 >= -1e-6) & (l1 >= -1e-6) & (l2 >= -1e-6)
        z = l0 * z0 + l1 * z1 + l2 * z2
        sub = hm[rmin:rmax + 1, cmin:cmax + 1]
        sub[inside] = z[inside]
    if fill:
        hm = fill_holes(hm)
    return hm


def fill_holes(hm, _depth=0):
    """Fills NaN cells (edges, gaps between exports) with a smooth surface between the known
    heights: a coarse-to-fine pyramid (each level a quarter the size, filled the same way and
    scaled back up), then relaxation of the filled cells only. One cell per sweep, as before,
    took hours across the 2 km of desert between town and Pedra de Lume."""
    missing = np.isnan(hm)
    if not missing.any():
        return hm
    if _depth == 0:
        log(f"filling {missing.sum()} heightmap holes")
    if not (~missing).any():
        return np.zeros_like(hm)
    rows, cols = hm.shape
    if rows * cols > 40000:
        f = 4
        pr, pc = (-rows) % f, (-cols) % f
        padded = np.pad(hm, ((0, pr), (0, pc)), constant_values=np.nan)
        blocks = padded.reshape((rows + pr) // f, f, (cols + pc) // f, f)
        cnt = (~np.isnan(blocks)).sum(axis=(1, 3))
        sm = np.nansum(blocks, axis=(1, 3))
        coarse = np.where(cnt > 0, sm / np.maximum(cnt, 1), np.nan)
        coarse = fill_holes(coarse, _depth + 1)
        # bilinear back up to full size (cell centres)
        cr, cc = coarse.shape
        yi = np.clip((np.arange(rows) + 0.5) / f - 0.5, 0, cr - 1)
        xi = np.clip((np.arange(cols) + 0.5) / f - 0.5, 0, cc - 1)
        y0 = np.floor(yi).astype(int); x0 = np.floor(xi).astype(int)
        y1 = np.minimum(y0 + 1, cr - 1); x1 = np.minimum(x0 + 1, cc - 1)
        ty = (yi - y0)[:, None]; tx = (xi - x0)[None, :]
        up = (coarse[y0][:, x0] * (1 - tx) + coarse[y0][:, x1] * tx) * (1 - ty) \
            + (coarse[y1][:, x0] * (1 - tx) + coarse[y1][:, x1] * tx) * ty
        hm = np.where(missing, up, hm)
        sweeps = 12
    else:
        for _ in range(2000):
            if not np.isnan(hm).any():
                break
            padded = np.pad(hm, 1, mode="edge")
            neigh = np.stack([padded[:-2, 1:-1], padded[2:, 1:-1], padded[1:-1, :-2], padded[1:-1, 2:]])
            fill = np.nanmean(neigh, axis=0)
            hm = np.where(np.isnan(hm), fill, hm)
        hm = np.nan_to_num(hm, nan=np.nanmin(hm))
        sweeps = 40
    # smooth the filled cells towards their neighbours (the known heights stay put)
    for _ in range(sweeps):
        padded = np.pad(hm, 1, mode="edge")
        avg = (padded[:-2, 1:-1] + padded[2:, 1:-1] + padded[1:-1, :-2] + padded[1:-1, 2:]) * 0.25
        hm = np.where(missing, avg, hm)
    return hm


# ------------------------------------------------------------------ DXF -------
def poly_area(pts):
    x, y = pts[:, 0], pts[:, 1]
    return 0.5 * (np.dot(x, np.roll(y, -1)) - np.dot(y, np.roll(x, -1)))


def point_in_poly(px, py, pts):
    inside = False
    n = len(pts)
    j = n - 1
    for i in range(n):
        xi, yi = pts[i]
        xj, yj = pts[j]
        if (yi > py) != (yj > py) and px < (xj - xi) * (py - yi) / (yj - yi + 1e-12) + xi:
            inside = not inside
        j = i
    return inside


def seg_dist(p, a, b):
    """Distance from points p (N,2) to segment ab."""
    ab = b - a
    t = np.clip(((p - a) @ ab) / max(ab @ ab, 1e-12), 0, 1)
    return np.linalg.norm(p - (a + t[:, None] * ab), axis=1)


def polyline_dist(p, line):
    d = np.full(len(p), np.inf)
    for a, b in zip(line[:-1], line[1:]):
        d = np.minimum(d, seg_dist(p, a, b))
    return d


def resample(line, step):
    out = [line[0]]
    for a, b in zip(line[:-1], line[1:]):
        seg = np.linalg.norm(b - a)
        n = max(1, int(seg // step))
        for k in range(1, n + 1):
            out.append(a + (b - a) * k / n)
    return np.array(out)


def clean_polygon(pts):
    pts = np.asarray(pts, dtype=np.float64)
    if len(pts) > 1 and np.allclose(pts[0], pts[-1]):
        pts = pts[:-1]
    keep = [pts[0]]
    for p in pts[1:]:
        if np.linalg.norm(p - keep[-1]) > 0.05:
            keep.append(p)
    pts = np.array(keep)
    if len(pts) > 3 and np.linalg.norm(pts[0] - pts[-1]) < 0.05:
        pts = pts[:-1]
    return pts


def load_topo_dxf(path):
    doc = ezdxf.readfile(path)
    msp = doc.modelspace()
    out = {"buildings": [], "heights": [], "axes": [], "contours": [], "trees": [], "green": [], "frame": None}
    for e in msp:
        lay, t = e.dxf.layer, e.dxftype()
        if lay == "TPX_BUILDINGS" and t == "LWPOLYLINE":
            pts = clean_polygon([(p[0], p[1]) for p in e.get_points("xy")])
            if len(pts) >= 3:
                out["buildings"].append(pts)
        elif lay == "TPX_BUILDING_HEIGHTS_TEXT" and t == "TEXT":
            m = re.search(r"([\d.]+)", e.dxf.text)
            if m:
                out["heights"].append((e.dxf.insert[0], e.dxf.insert[1], float(m.group(1))))
        elif lay == "TPX_ROADS_AXES" and t == "LWPOLYLINE":
            pts = np.array([(p[0], p[1]) for p in e.get_points("xy")], dtype=np.float64)
            if len(pts) >= 2:
                out["axes"].append(pts)
        elif lay == "TPX_ROADS_CONTOURS" and t == "LWPOLYLINE":
            pts = np.array([(p[0], p[1]) for p in e.get_points("xy")], dtype=np.float64)
            if e.closed:
                pts = np.vstack([pts, pts[:1]])
            out["contours"].append(pts)
        elif lay == "TPX_VEGETATION_TREES_INDIVIDUAL" and t == "INSERT":
            m = re.match(r"TREETR(\d+)_CR(\d+)", e.dxf.name)
            trunk, crown = (int(m.group(1)), int(m.group(2)) / 10.0) if m else (4, 5.0)
            out["trees"].append((e.dxf.insert[0], e.dxf.insert[1], trunk, crown))
        elif lay == "TPX_VEGETATION_GREEN_SPACES" and t == "LWPOLYLINE":
            pts = clean_polygon([(p[0], p[1]) for p in e.get_points("xy")])
            if len(pts) >= 3:
                out["green"].append(pts)
        elif lay == "TPX_FRAME_PROJECT" and t == "LWPOLYLINE":
            pts = np.array([(p[0], p[1]) for p in e.get_points("xy")])
            out["frame"] = (pts[:, 0].max() - pts[:, 0].min(), pts[:, 1].max() - pts[:, 1].min())
            out["frame_box"] = (pts[:, 0].min(), pts[:, 1].min(), pts[:, 0].max(), pts[:, 1].max())
    return out


def load_cad_dxf(path):
    """Minimal ASCII DXF reader for cadmapper's POLYLINE/VERTEX entities."""
    lines = Path(path).read_text(errors="replace").splitlines()
    pairs = [(lines[i].strip(), lines[i + 1].strip()) for i in range(0, len(lines) - 1, 2)]
    polys = {}
    cur, cur_layer, ent, layer, vx, vy = None, None, None, None, None, None

    def flush_vertex():
        if ent == "VERTEX" and cur is not None and vx is not None:
            cur.append((vx, vy))

    for code, val in pairs:
        if code == "0":
            flush_vertex()
            if val == "SEQEND" and cur is not None:
                polys.setdefault(cur_layer, []).append(np.array(cur))
                cur = None
            ent, layer, vx, vy = val, None, None, None
            if val == "POLYLINE":
                cur = []
        elif code == "8":
            layer = val
            if ent == "POLYLINE":
                cur_layer = val
        elif code == "10":
            vx = float(val)
        elif code == "20":
            vy = float(val)
    return {k: [p for p in v if len(p) >= 2] for k, v in polys.items()}


# ------------------------------------------------------------ alignment -------
def nearest(src, dst):
    """For each src point, index and distance of nearest dst point (brute force, small sets)."""
    d2 = ((src[:, None, :] - dst[None, :, :]) ** 2).sum(-1)
    idx = d2.argmin(1)
    return idx, np.sqrt(d2[np.arange(len(src)), idx])


def translation_vote(src, dst, lim=1500):
    """Coarse translation dst ≈ src + t by voting over all point pairs (3 m bins). Returns t,
    the winning vote count and the runner-up's (a real overlap wins by far; no overlap gives
    a flat histogram whose top is just noise)."""
    diffs = (dst[None, :, :] - src[:, None, :]).reshape(-1, 2)
    H, xe, ye = np.histogram2d(diffs[:, 0], diffs[:, 1], bins=[np.arange(-lim, lim, 3.0)] * 2)
    i, j = np.unravel_index(H.argmax(), H.shape)
    t = np.array([(xe[i] + xe[i + 1]) / 2, (ye[j] + ye[j + 1]) / 2])
    top = H[i, j]
    H[max(0, i - 2):i + 3, max(0, j - 2):j + 3] = 0      # neighbours of the peak split its votes
    return t, float(top), float(H.max())


def translation_candidates(src, dst, lim, n=8):
    """The n strongest translation votes (3 m bins, each peak's neighbours cleared)."""
    diffs = (dst[None, :, :] - src[:, None, :]).reshape(-1, 2)
    H, xe, ye = np.histogram2d(diffs[:, 0], diffs[:, 1], bins=[np.arange(-lim, lim, 3.0)] * 2)
    out = []
    for _ in range(n):
        i, j = np.unravel_index(H.argmax(), H.shape)
        if H[i, j] <= 0:
            break
        out.append(np.array([(xe[i] + xe[i + 1]) / 2, (ye[j] + ye[j + 1]) / 2]))
        H[max(0, i - 3):i + 4, max(0, j - 3):j + 4] = 0
    return out


def align_similarity(src, dst, lim=4000, t0=None, translate_only=False, centred=False):
    """Find R(theta), t with dst ≈ R src + t (both datasets are in metres, so scale is fixed at 1).
    Coarse translation vote over all point pairs, then ICP on close matches only (the two
    exports cover different, partly overlapping areas, so most points have no partner). With
    many points the top vote can be a coincidence: the best few votes are each refined and the
    one matching the most points wins."""
    if t0 is None:
        # centred: both sets cover the same place (OSM / Open Buildings vs the map), so the
        # offset is near the difference of their means; the vote window is centred there
        # (from the map's corner it was over 4 km once Palmeira widened the map to 10 km)
        shift = (dst.mean(0) - src.mean(0)) if centred and len(src) and len(dst) else np.zeros(2)
        best = None
        for tc in translation_candidates(src + shift, dst, lim):
            tc = tc + shift
            r = align_similarity(src, dst, lim, t0=tc, translate_only=translate_only)
            if best is None or (r[4], -r[3]) > (best[4], -best[3]):
                best = r
        return best
    t = np.asarray(t0, float)
    R = np.eye(2)
    cutoff = 8.0
    for it in range(40):
        moved = src @ R.T + t
        idx, d = nearest(moved, dst)
        m = d <= cutoff
        if m.sum() < 10:
            break
        A, B = src[m], dst[idx[m]]
        ma, mb = A.mean(0), B.mean(0)
        if translate_only:
            t = mb - R @ ma
            cutoff = max(3.0, cutoff * 0.9)
            continue
        U, _S, Vt = np.linalg.svd((B - mb).T @ (A - ma))
        D = np.diag([1, np.sign(np.linalg.det(U @ Vt))])
        R = U @ D @ Vt
        t = mb - R @ ma
        cutoff = max(3.0, cutoff * 0.9)
    moved = src @ R.T + t
    _, d = nearest(moved, dst)
    inl = d <= 4.0
    return 1.0, R, t, float(np.median(d[inl])) if inl.any() else 1e9, int(inl.sum())


MERGE_DUP_DIST = 4.0            # a road vertex this close to a first-export road is a duplicate (m)


def _xf(pts, R, t):
    pts = np.asarray(pts, dtype=np.float64)
    return pts @ R.T + t


def _near_dist(q, ref):
    """Distance from each point of q (k x 2) to the nearest point of ref (m x 2), in chunks."""
    out = np.full(len(q), np.inf)
    for k in range(0, len(ref), 4096):
        r = ref[k:k + 4096]
        out = np.minimum(out, np.sqrt(((q[:, None, :] - r[None, :, :]) ** 2).sum(-1)).min(1))
    return out


def open_buildings_centroids(path):
    """Google Open Buildings centroids in local metres (east, north) around the file's centre;
    the common ground for placing exports that don't overlap any other."""
    import csv
    pts = []
    with open(path, newline="") as f:
        for r in csv.DictReader(f):
            nums = list(map(float, re.findall(r"-?\d+\.\d+", r["geometry"])))
            pts.append((np.mean(nums[0::2]), np.mean(nums[1::2])))
    pts = np.array(pts)
    lon0, lat0 = pts.mean(0)
    mlat = 110574.0
    mlon = 111320.0 * math.cos(math.radians(lat0))
    # (lat, lon) -> the same local metres, for PLACE_HINTS
    open_buildings_centroids.to_local = lambda lat, lon: np.array([(lon - lon0) * mlon, (lat - lat0) * mlat])
    return np.c_[(pts[:, 0] - lon0) * mlon, (pts[:, 1] - lat0) * mlat]


def place_by_hint(cent, gob, corner):
    """An export placed at a known south-west corner (PLACE_HINTS, local Open Buildings metres),
    refined on the footprints round its buildings when at least 3 of them have a partner."""
    t = np.asarray(corner, float)
    m = cent + t
    near = gob[np.min(np.hypot(*(gob[:, None, :] - m[None, :, :]).transpose(2, 0, 1)), axis=1) < 40.0] if len(m) else gob[:0]
    if len(near) >= 3:
        _s, R, t2, resid, n = align_similarity(cent, near, t0=t, translate_only=True)
        if n >= 3 and resid < 2.0 and np.linalg.norm(t2 - t) < 40.0:
            return t2, resid, n
    return t, 0.0, 0


def place_on_open_buildings(cent, gob):
    """Translation taking an export's building centroids onto the Open Buildings ones. The raw
    vote can tie for an export with few buildings, so the strongest votes are each refined and
    scored by how many buildings then sit within 3 m of a footprint: (t, best score, runner-up
    score, residual, matches). A real fit beats every other offset by far."""
    t, top, second_v = translation_vote(cent, gob, lim=4000)
    if top >= MERGE_MIN_VOTES and top >= 1.3 * second_v:
        _s, R, t, resid, n = align_similarity(cent, gob, t0=t, translate_only=True)
        return t, top, second_v, resid, n
    # a tie: few buildings. Score the candidate offsets by fit instead (the scores replace the votes)
    scored = []
    for tc in translation_candidates(cent, gob, 4000, n=60):
        near = gob[np.hypot(*(gob - (cent.mean(0) + tc)).T) < np.ptp(cent, 0).max() + 200]
        if len(near) < 10:
            continue
        _s, R, t, resid, n = align_similarity(cent, near, t0=tc, translate_only=True)
        # mutual nearest matches within 3 m, against the footprints round the export's buildings:
        # dropped on the dense town centre, many buildings match by chance, but so many more
        # footprints there have no partner that the score stays low
        m = cent + t
        i1, d1 = nearest(m, near)
        i2, d2 = nearest(near, m)
        mutual = sum(1 for a in range(len(m)) if d1[a] < 3.0 and i2[i1[a]] == a)
        n_ob = max(1, int((d2 < 15.0).sum()))
        scored.append((mutual / math.sqrt(len(m) * n_ob), t, resid, n, mutual))
    scored.sort(key=lambda x: -x[0])
    if not scored:
        return np.zeros(2), 0.0, 0.0, 99.0, 0
    best = scored[0]
    # the runner-up must be a different place, not the same fit found twice
    second = next((x[0] for x in scored[1:] if np.linalg.norm(x[1] - best[1]) > 25.0), 0.0)
    log(f"merge: Open Buildings vote tied ({top:.0f} vs {second_v:.0f}); best fit: {best[4]} mutual matches, "
        f"score {best[0]:.2f} vs {second:.2f} at the next best place")
    if best[0] < 0.25 or best[0] < 1.4 * second:
        return best[1], 0.0, 1.0, best[2], best[3]
    return best[1], float(MERGE_MIN_VOTES), 0.0, best[2], best[3]


SEAM_EDGE = 20.0        # m: a road end this close to an export's edge was cut by the export
SEAM_REACH = 60.0       # m: furthest a cut road is joined to its continuation in a neighbour export
SEAM_TURN = 35.0        # degrees: the two ends must point at each other within this


def _bezier(p0, p1, p2, p3, step=3.0):
    L = np.linalg.norm(p3 - p0) + 1e-6
    n = max(2, int(L / step) + 1)
    t = np.linspace(0.0, 1.0, n)[:, None]
    return ((1 - t) ** 3) * p0 + 3 * ((1 - t) ** 2) * t * p1 + 3 * (1 - t) * (t ** 2) * p2 + (t ** 3) * p3


def _extend(axes, a, k, piece):
    """Carry road a on along `piece` (which starts at its end k): part of the same road, so later
    steps don't drop the join as a short stub."""
    axes[a] = np.vstack([axes[a], piece[1:]]) if k == 1 else np.vstack([piece[::-1][:-1], axes[a]])


def _trim_end(axes, a, k, cut):
    """Shorten road a by up to `cut` m at end k (0: start, 1: end), never below 8 m; returns the
    new end point."""
    ax = axes[a] if k == 1 else axes[a][::-1]
    seg = np.linalg.norm(np.diff(ax, axis=0), axis=1)
    total = float(seg.sum())
    cut = min(cut, max(0.0, total - 8.0))
    left = cut
    m = len(ax) - 1
    while left > 1e-6 and m > 0:
        if seg[m - 1] <= left:
            left -= seg[m - 1]
            m -= 1
        else:
            t = left / seg[m - 1]
            p = ax[m] + (ax[m - 1] - ax[m]) * t
            ax = np.vstack([ax[:m], p])
            left = 0.0
            m = -1
    if m >= 0:
        ax = ax[:m + 1]
    axes[a] = ax if k == 1 else ax[::-1]
    return axes[a][-1] if k == 1 else axes[a][0]


def stitch_seams(axes, axis_src, boxes):
    """Exports cut roads at their frame, and the road on the other side of a seam rarely lines up:
    a gap, or a few metres sideways. Every road left dead-ending at an export edge with more
    map beyond it is joined to where it carries on:
      1. to a dead end of another export's road, on a smooth S-curve following both roads
         (sideways offsets allowed), best pairs first;
      2. otherwise to the nearest road ahead of it (a T-junction; a vertex is added there so
         the game's road graph sees the junction)."""
    axes[:] = [np.asarray(a, float) for a in axes]
    def frame_edge(p, b):
        x0, y0, x1, y1 = boxes[b]
        d = [(p[0] - x0, np.array([-1.0, 0.0])), (x1 - p[0], np.array([1.0, 0.0])),
             (p[1] - y0, np.array([0.0, -1.0])), (y1 - p[1], np.array([0.0, 1.0]))]
        return min(d, key=lambda e: e[0])
    def inside_any(p, skip):
        return any(x0 <= p[0] <= x1 and y0 <= p[1] <= y1 for k, (x0, y0, x1, y1) in enumerate(boxes) if k != skip)
    # all road points (every 3 m) in a hash, to tell dead ends and to find roads ahead
    CELL = 16.0
    grid = {}
    for a, ax in enumerate(axes):
        for q in resample(ax, 3.0):
            grid.setdefault((int(q[0] // CELL), int(q[1] // CELL)), []).append((a, q))
    def near_pts(p, r):
        out = []
        cx, cy = int(p[0] // CELL), int(p[1] // CELL)
        k = int(r // CELL) + 1
        for i in range(cx - k, cx + k + 1):
            for j in range(cy - k, cy + k + 1):
                out += grid.get((i, j), [])
        return out
    def is_other_end(b, v, src):
        """v (on road b) is the cut-off end of a road from another export: two roads stopping
        face to face at a seam don't meet yet."""
        return axis_src[b] != src and min(np.linalg.norm(v - axes[b][0]), np.linalg.norm(v - axes[b][-1])) < 8.0
    ends = []
    for a, ax in enumerate(axes):
        if axis_src[a] < 0 or len(ax) < 2:
            continue
        for k in (0, 1):
            p = ax[0] if k == 0 else ax[-1]
            q = ax[min(3, len(ax) - 1)] if k == 0 else ax[max(-4, -len(ax))]
            dvec = p - q
            n = np.linalg.norm(dvec)
            if n < 1e-6:
                continue
            dvec = dvec / n
            dist, out = frame_edge(p, axis_src[a])
            if dist > SEAM_EDGE or not inside_any(p + out * 20.0, axis_src[a]):
                continue                               # not at a seam (the map's outer edge, or mid-export)
            if any(b != a and np.linalg.norm(v - p) < 6.0 and not is_other_end(b, v, axis_src[a])
                   for b, v in near_pts(p, 6.0)):
                continue                               # already meets another road (not just its cut end)
            ends.append((a, k, p, dvec))
    cos_g = math.cos(math.radians(75.0))
    cos_par = math.cos(math.radians(55.0))
    pairs = []
    for i, (a, ka, pa, da) in enumerate(ends):
        for j in range(i + 1, len(ends)):
            b, kb, pb, db = ends[j]
            if axis_src[a] == axis_src[b]:
                continue
            gap = pb - pa
            L = np.linalg.norm(gap)
            if L > SEAM_REACH or L < 0.3:
                continue
            g = gap / L
            fa, fb = float(np.dot(da, g)), float(np.dot(db, -g))
            if float(np.dot(da, -db)) < cos_par:
                continue                               # not the same road carrying on
            ahead = float(np.dot(gap, da))
            side = float(np.linalg.norm(gap - ahead * da))
            if side > 15.0 or ahead < -6.0:
                continue                               # too far sideways, or overlapping backwards
            if L > 25.0 and (fa < cos_g or fb < cos_g):
                continue                               # far apart: they must point at each other
            pairs.append((L + 2.0 * side, i, j, L))
    pairs.sort()
    used = set()
    n_pair = n_tee = 0
    for _score, i, j, L in pairs:
        if i in used or j in used:
            continue
        used |= {i, j}
        a, ka, pa, da = ends[i]
        b, kb, pb, db = ends[j]
        # sideways offset between the two: trim both back so the S-curve has room to be gentle
        g = pb - pa
        side = float(np.linalg.norm(g - np.dot(g, da) * da))
        if side > 0.5:
            cut = min(14.0, 5.0 * side)
            pa = _trim_end(axes, a, ka, cut)
            pb = _trim_end(axes, b, kb, cut)
            L = float(np.linalg.norm(pb - pa))
        h = max(L * 0.4, 3.0)
        _extend(axes, a, ka, _bezier(pa, pa + da * h, pb + db * h, pb))
        n_pair += 1
    # T-junctions for the rest
    cos_t = math.cos(math.radians(40.0))
    for i, (a, ka, pa, da) in enumerate(ends):
        if i in used:
            continue
        best = None
        for b, v in near_pts(pa, 32.0):
            if b == a:
                continue
            to = v - pa
            L = np.linalg.norm(to)
            if L < 1.0 or L > 32.0:
                continue
            c = float(np.dot(da, to / L))
            if c < cos_t:
                continue
            score = L * (2.0 - c)
            if best is None or score < best[0]:
                best = (score, b, v, L)
        if best is None:
            continue
        _s, b, v, L = best
        ax = axes[b]
        k = int(np.argmin(np.linalg.norm(ax - v, axis=1)))
        if np.linalg.norm(ax[k] - v) > 2.0:            # make the meeting point a vertex of that road
            seg = np.linalg.norm(np.diff(ax, axis=0), axis=1)
            best_k, best_d = 0, 1e9
            for m in range(len(ax) - 1):
                ab = ax[m + 1] - ax[m]
                t = float(np.clip(np.dot(v - ax[m], ab) / max(np.dot(ab, ab), 1e-9), 0, 1))
                d = np.linalg.norm(ax[m] + ab * t - v)
                if d < best_d:
                    best_k, best_d = m, d
            axes[b] = np.insert(ax, best_k + 1, v, axis=0)
        _extend(axes, a, ka, _bezier(pa, pa + da * L * 0.45, v - (v - pa) * 0.2, v))
        used.add(i)
        for j2, (b2, kb2, pb2, _db2) in enumerate(ends):   # the road it joined counts as joined there too
            if j2 not in used and b2 == b and np.linalg.norm(pb2 - v) < 12.0:
                used.add(j2)
        n_tee += 1
    log(f"merge: seams: {len(ends)} roads dead-ending at an export edge; {n_pair} joined to their "
        f"continuation, {n_tee} to the road ahead, {len(ends) - len(used)} left")


def _tree_fit_ok(o_trees, ref_trees, t0):
    _s, R, t, resid, n = align_similarity(o_trees, ref_trees, t0=t0)
    log(f"merge: weaker tree vote: fit at ({t[0]:.1f}, {t[1]:.1f}), {n} shared trees, median {resid:.2f} m")
    return n >= 20 and resid < 1.0


def merge_topos(parts, open_buildings=None):
    """parts: [(topo_dxf_dict, glb_triangles)], the first is the reference. Returns one merged
    (topo, tris) in a frame whose lower-left corner is (0, 0), plus a list of the source frames
    (x0, y0, x1, y1) in that frame. Extra exports are aligned to the first by their buildings
    (same data source, so a rigid fit) or, when an export overlaps none merged so far, both are
    placed on Google Open Buildings and the offset between the two is used; in an overlap the
    data merged first wins."""
    ref, ref_tris = parts[0]
    topo = {k: (list(v) if isinstance(v, list) else v) for k, v in ref.items()}
    tris = [ref_tris]
    boxes = [ref["frame_box"]]
    axis_src = [0] * len(topo["axes"])
    ref_cent = np.array([p.mean(0) for p in ref["buildings"]])
    ref_road_pts = np.concatenate([resample(a, 2.0) for a in ref["axes"]]) if ref["axes"] else np.zeros((0, 2))
    ref_trees = np.array([(x, y) for x, y, *_ in ref["trees"]]) if ref["trees"] else np.zeros((0, 2))
    gob = open_buildings_centroids(open_buildings) if open_buildings and Path(open_buildings).exists() else None
    ref_on_gob = None
    for other, o_tris in parts[1:]:
        cent = np.array([p.mean(0) for p in other["buildings"]])
        t0, top, second = translation_vote(cent, ref_cent, lim=3000)
        o_trees = np.array([(x, y) for x, y, *_ in other["trees"]]) if other["trees"] else np.zeros((0, 2))
        tt0, ttop, tsec = (translation_vote(o_trees, ref_trees, lim=3000)
                           if len(o_trees) >= 50 and len(ref_trees) >= 50 else (None, 0.0, 0.0))
        in_merged, top_o, sec_o = True, 0.0, 1.0
        if top >= MERGE_MIN_VOTES and top >= MERGE_VOTE_RATIO * second:
            _s, R, t, resid, n_inl = align_similarity(cent, ref_cent, t0=t0)
            log(f"merge: export aligned on the merged map with rotation {math.degrees(math.atan2(R[1, 0], R[0, 0])):.3f}°, "
                f"translation ({t[0]:.1f}, {t[1]:.1f}), {n_inl} shared buildings, median residual {resid:.2f} m")
        elif (ttop >= 3 * MERGE_MIN_VOTES and ttop >= 2.0 * tsec) or (ttop >= 25 and ttop >= 3.0 * tsec
                and _tree_fit_ok(o_trees, ref_trees, tt0)):
            # few buildings in common, but the trees (same Overture source) overlap: a rigid fit on
            # them. A weaker vote (a small overlap) counts only if it then lines up 20+ trees
            # within a metre, which chance doesn't do.
            _s, R, t, resid, n_inl = align_similarity(o_trees, ref_trees, t0=tt0)
            log(f"merge: export aligned on the merged map by its trees (building votes {top:.0f} vs {second:.0f}, "
                f"tree votes {ttop:.0f} vs {tsec:.0f}): rotation {math.degrees(math.atan2(R[1, 0], R[0, 0])):.3f}°, "
                f"translation ({t[0]:.1f}, {t[1]:.1f}), {n_inl} shared trees, median residual {resid:.2f} m")
        else:
            log(f"merge: tree votes {ttop:.0f} vs {tsec:.0f} (not enough to place by trees)")
            if gob is None:
                sys.exit("merge: the export overlaps no other and there is no Open Buildings file to place it")
            if ref_on_gob is None:
                rc0 = np.array([p.mean(0) for p in parts[0][0]["buildings"]])
                ref_on_gob = place_on_open_buildings(rc0, gob)
                log(f"merge: first export on Open Buildings: {ref_on_gob[4]} matches, median {ref_on_gob[3]:.2f} m "
                    f"(votes {ref_on_gob[1]:.0f} vs {ref_on_gob[2]:.0f})")
            hint = PLACE_HINTS.get(other.get("src", ""))
            if hint is not None:
                to, resid, n_inl = place_by_hint(cent, gob, open_buildings_centroids.to_local(*hint))
                top_o, sec_o = float(MERGE_MIN_VOTES), 0.0
                log(f"merge: {other['src']} placed by its hint (lat {hint[0]}, lon {hint[1]}), "
                    + (f"refined on {n_inl} Open Buildings footprints, median {resid:.2f} m" if n_inl else "not refined"))
            else:
                to, top_o, sec_o, resid, n_inl = place_on_open_buildings(cent, gob)
            in_merged = False
            R = np.eye(2)
            t = to - ref_on_gob[0]
            log(f"merge: export overlaps none merged so far (votes {top:.0f} vs {second:.0f}); placed by Open "
                f"Buildings: translation ({t[0]:.1f}, {t[1]:.1f}), {n_inl} matches (votes {top_o:.0f} vs {sec_o:.0f}), "
                f"median {resid:.2f} m")
            if top_o < MERGE_MIN_VOTES or top_o < 1.3 * sec_o:
                sys.exit("merge: could not place the export on Open Buildings either")
        # an export with only a handful of buildings (the airport: 12) can be placed with fewer
        # matches when the Open Buildings fit is unambiguous (refined score far above any other place)
        min_inl = 6 if (not in_merged and top_o >= MERGE_MIN_VOTES and sec_o == 0.0 and resid < 1.5) else 10
        if not in_merged and other.get("src", "") in PLACE_HINTS:
            min_inl = 0         # placed where the locator found it
        if resid > ALIGN_MAX_RESIDUAL or n_inl < min_inl:
            sys.exit("merge: the exports do not overlap enough to be aligned (need shared buildings)")
        merged_boxes = list(boxes)
        def in_ref(p, m=0.0):
            return any(x0 + m <= p[0] <= x1 - m and y0 + m <= p[1] <= y1 - m for x0, y0, x1, y1 in merged_boxes)
        n_b = 0
        for poly in other["buildings"]:
            g = _xf(poly, R, t)
            c = g.mean(0)
            if in_ref(c) or (len(ref_cent) and np.min(np.hypot(*(ref_cent - c).T)) < 3.0):
                continue
            topo["buildings"].append(g)
            n_b += 1
        topo["heights"] += [(*_xf([[x, y]], R, t)[0], h) for x, y, h in other["heights"]]
        # roads: drop the stretches that duplicate a first-export road, keep the rest (each kept
        # run is extended by one vertex so it still meets the road it continues)
        n_r = 0
        for axis in other["axes"]:
            a = resample(_xf(axis, R, t), 3.0)
            dup = _near_dist(a, ref_road_pts) < MERGE_DUP_DIST if len(ref_road_pts) else np.zeros(len(a), bool)
            k = 0
            while k < len(a):
                if dup[k]:
                    k += 1
                    continue
                j = k
                while j < len(a) and not dup[j]:
                    j += 1
                run = a[max(0, k - 1):min(len(a), j + 1)]
                if len(run) >= 2 and np.linalg.norm(np.diff(run, axis=0), axis=1).sum() >= 6.0:
                    topo["axes"].append(run)
                    axis_src.append(len(boxes))
                    n_r += 1
                k = j
        topo["contours"] += [_xf(c, R, t) for c in other["contours"]]
        n_t = 0
        for x, y, trunk, crown in other["trees"]:
            q = _xf([[x, y]], R, t)[0]
            if in_ref(q) or (len(ref_trees) and np.min(np.hypot(*(ref_trees - q).T)) < 2.0):
                continue
            topo["trees"].append((q[0], q[1], trunk, crown))
            n_t += 1
        topo["green"] += [g for g in (_xf(p, R, t) for p in other["green"]) if not in_ref(g.mean(0))]
        bx = _xf([[other["frame_box"][0], other["frame_box"][1]], [other["frame_box"][2], other["frame_box"][3]]], R, t)
        boxes.append((bx[:, 0].min(), bx[:, 1].min(), bx[:, 0].max(), bx[:, 1].max()))
        tt = o_tris.copy()
        tt[..., :2] = tt[..., :2] @ R.T + t
        tris.append(tt)
        log(f"merge: +{n_b} buildings, +{n_r} road pieces, +{n_t} trees from the extra export")
        ref_cent = np.array([p.mean(0) for p in topo["buildings"]])
        ref_road_pts = np.concatenate([resample(a, 2.0) for a in topo["axes"]]) if topo["axes"] else ref_road_pts
        ref_trees = np.array([(x, y) for x, y, *_ in topo["trees"]]) if topo["trees"] else ref_trees
    stitch_seams(topo["axes"], axis_src, boxes)
    # shift everything so the union of the frames starts at (0, 0)
    ux0 = min(b[0] for b in boxes)
    uy0 = min(b[1] for b in boxes)
    ux1 = max(b[2] for b in boxes)
    uy1 = max(b[3] for b in boxes)
    sh = np.array([ux0, uy0])
    topo["buildings"] = [np.asarray(p) - sh for p in topo["buildings"]]
    topo["heights"] = [(x - ux0, y - uy0, h) for x, y, h in topo["heights"]]
    topo["axes"] = [np.asarray(a) - sh for a in topo["axes"]]
    topo["contours"] = [np.asarray(c) - sh for c in topo["contours"]]
    topo["trees"] = [(x - ux0, y - uy0, tr, cr) for x, y, tr, cr in topo["trees"]]
    topo["green"] = [np.asarray(g) - sh for g in topo["green"]]
    topo["frame"] = (ux1 - ux0, uy1 - uy0)
    topo["frame_box"] = (0.0, 0.0, ux1 - ux0, uy1 - uy0)
    boxes = [(b[0] - ux0, b[1] - uy0, b[2] - ux0, b[3] - uy0) for b in boxes]
    for tt in tris:
        tt[..., 0] -= ux0
        tt[..., 1] -= uy0
    log(f"merge: {len(parts)} exports, union frame {ux1 - ux0:.0f} x {uy1 - uy0:.0f} m")
    return topo, tris, boxes


SEAM_FADE = 50.0   # m: the exports cross-fade over this much of their overlap (no cliff at the seam)


def _feather(hm, h2, both, step):
    """Where export 1 (hm) meets the part only export 2 (h2) covers, cross-fade from h2 at the
    edge to hm SEAM_FADE metres in, over the cells both cover. The two exports' heights differ
    locally by up to a few metres, and a hard switch left a cliff along the seam."""
    only2 = np.isnan(hm) & ~np.isnan(h2)
    if not only2.any() or not both.any():
        return hm
    n = int(round(SEAM_FADE / step))
    dist = np.full(hm.shape, np.inf, dtype=np.float32)
    front = only2.copy()
    seen = only2.copy()
    for d in range(1, n + 1):
        grown = front.copy()
        grown[1:, :] |= front[:-1, :]
        grown[:-1, :] |= front[1:, :]
        grown[:, 1:] |= front[:, :-1]
        grown[:, :-1] |= front[:, 1:]
        new = grown & ~seen & both
        if not new.any():
            break
        dist[new] = d
        seen |= new
        front = new
    w = np.clip(dist / n, 0.0, 1.0)            # 0 at the seam (export 2), 1 inside (export 1)
    near = both & np.isfinite(dist)
    out = hm.copy()
    out[near] = w[near] * hm[near] + (1.0 - w[near]) * h2[near]
    log(f"merge: seam cross-faded over {int(near.sum())} cells ({SEAM_FADE:.0f} m)")
    return out


SEAM_HEAL = 40.0   # m: each side of a seam the ground is eased towards a blurred copy (no steps)


def _box_blur(a, r):
    """Mean over a (2r+1)² square, three times over (close to a Gaussian), edges clamped."""
    for _ in range(3):
        for ax in (0, 1):
            p = np.pad(a, [(r, r) if k == ax else (0, 0) for k in (0, 1)], mode="edge")
            c = np.cumsum(p, axis=ax, dtype=np.float64)
            c = np.concatenate([np.zeros_like(np.take(c, [0], axis=ax)), c], axis=ax)
            a = ((np.take(c, range(2 * r + 1, c.shape[ax]), axis=ax) - np.take(c, range(0, c.shape[ax] - 2 * r - 1), axis=ax)) / (2 * r + 1)).astype(np.float32)
    return a


def _heal_seams(hm, owner, step):
    """Where the ground comes from a different export (or the filled gap between two), the two
    rarely meet exactly: steps of a metre or more along a straight line. Near every such seam the
    height is eased towards a blurred copy, fully at the seam and not at all SEAM_HEAL m away."""
    seam = np.zeros(hm.shape, bool)
    seam[:, 1:] |= owner[:, 1:] != owner[:, :-1]
    seam[:, :-1] |= owner[:, 1:] != owner[:, :-1]
    seam[1:, :] |= owner[1:, :] != owner[:-1, :]
    seam[:-1, :] |= owner[1:, :] != owner[:-1, :]
    if not seam.any():
        return hm
    n = int(round(SEAM_HEAL / step))
    dist = np.full(hm.shape, n + 1, np.int32)
    dist[seam] = 0
    front = seam.copy()
    for d in range(1, n + 1):
        g = front.copy()
        g[1:, :] |= front[:-1, :]
        g[:-1, :] |= front[1:, :]
        g[:, 1:] |= front[:, :-1]
        g[:, :-1] |= front[:, 1:]
        new = g & (dist > d)
        dist[new] = d
        front = new
    x = np.clip(1.0 - dist / n, 0.0, 1.0)
    w = (x * x * (3 - 2 * x)).astype(np.float32)
    soft = _box_blur(hm.astype(np.float32), max(1, int(round(10.0 / step))))
    before = max(float(np.abs(np.diff(hm, axis=0))[seam[1:]].max()), float(np.abs(np.diff(hm, axis=1))[seam[:, 1:]].max()))
    out = hm * (1.0 - w) + soft * w
    after = max(float(np.abs(np.diff(out, axis=0))[seam[1:]].max()), float(np.abs(np.diff(out, axis=1))[seam[:, 1:]].max()))
    log(f"merge: seams eased over {int((w > 0).sum())} cells ({SEAM_HEAL:.0f} m each side): biggest step {before:.2f} -> {after:.2f} m")
    return out


def merged_heightmap(tris, boxes, W, H, step):
    """Rasterizes each export on the union grid; the first export wins, later ones are shifted
    in height to agree with it where they overlap, and the gaps of the union are filled; then
    the seams between them are eased."""
    hm = None
    owner = None
    for i, tt in enumerate(tris):
        h = rasterize_heightmap(tt, W, H, step, fill=False)
        if hm is None:
            hm = h
            owner = np.where(np.isnan(h), -1, 0).astype(np.int16)
            continue
        both = ~np.isnan(hm) & ~np.isnan(h)
        dz = float(np.median(hm[both] - h[both])) if both.any() else 0.0
        log(f"merge: export {i + 1} height offset {dz:+.2f} m over {int(both.sum())} shared cells")
        hm = _feather(hm, h + dz, both, step)
        owner = np.where(np.isnan(hm) & ~np.isnan(h), i, owner).astype(np.int16)
        hm = np.where(np.isnan(hm), h + dz, hm)
    return _heal_seams(fill_holes(hm), owner, step), np.isnan(hm)


# ----------------------------------------------------------------- main -------
MERCATOR_LAT = 16.76            # degrees: Espargos
MERCATOR_SQUARE = 0.5           # m: frames this close to square are the newer Web Mercator exports


def mercator_scale(topo):
    """Newer topoexport exports (from 11 Dec 2026: an exact 1042 m square here) are in Web
    Mercator metres, 1 / cos(latitude) = 4.4 % bigger than true metres on Sal; the older ones (not
    square) are in true metres. Checked on the data: E9192D fits the east export D230C5 at 0.9575
    (148 shared buildings, 0.32 m residual) and nothing at 1.0, and 75B70B fits Open Buildings
    with a 0.44 m median at 0.9575 against 1.71 m at 1.0. Heights are true metres in both."""
    w, h = topo["frame"]
    return math.cos(math.radians(MERCATOR_LAT)) if abs(w - h) < MERCATOR_SQUARE else 1.0


def scale_part(topo, tris, s):
    """Scale an export's ground plan (x, y) by s about its origin; heights stay."""
    if s == 1.0:
        return topo, tris
    f = lambda pts: np.asarray(pts, dtype=np.float64) * s
    topo = dict(topo)
    topo["buildings"] = [f(p) for p in topo["buildings"]]
    topo["axes"] = [f(p) for p in topo["axes"]]
    topo["contours"] = [f(p) for p in topo["contours"]]
    topo["green"] = [f(p) for p in topo["green"]]
    topo["heights"] = [(x * s, y * s, hh) for x, y, hh in topo["heights"]]
    topo["trees"] = [(x * s, y * s, tr, cr) for x, y, tr, cr in topo["trees"]]
    topo["frame"] = (topo["frame"][0] * s, topo["frame"][1] * s)
    topo["frame_box"] = tuple(v * s for v in topo["frame_box"])
    tris = np.array(tris, dtype=np.float64, copy=True)
    tris[..., :2] *= s
    return topo, tris


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--topo", action="append", default=None,
                    help="topoexport zip; repeat for neighbouring exports (the first is the reference)")
    ap.add_argument("--cad", default=str(DESKTOP / "sal-maps/cadmapper-espargos-sal-cv.zip"))
    ap.add_argument("--osm", default=str(ROOT / "data/osm/espargos.osm"))
    ap.add_argument("--island-osm", default=str(ROOT / "data/osm/sal.osm"),
                    help="the whole island (tools/fetch_osm.py --island): coastline, roads, places")
    ap.add_argument("--open-buildings", default=str(ROOT / "data/openbuildings/espargos.csv"),
                        help="Google Open Buildings CSV (tools/fetch_open_buildings.py), splits large footprints")
    ap.add_argument("--out", default=str(ROOT / "data/espargos"))
    args = ap.parse_args()
    if os.environ.get("CONVERT_RESUME"):
        import pickle
        with open(os.environ["CONVERT_RESUME"], "rb") as fh:
            st = pickle.load(fh)
        log(f"resumed from {os.environ['CONVERT_RESUME']}")
        return finish(st)
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)

    topo_zips = args.topo or [str(DESKTOP / z) for z in DEFAULT_TOPOS]
    parts = []
    with tempfile.TemporaryDirectory() as tmp:
        tmp = Path(tmp)
        for i, z in enumerate(topo_zips):
            zipfile.ZipFile(z).extractall(tmp / f"topo{i}")
            js, binchunk = load_glb(next((tmp / f"topo{i}").rglob("*.glb")))
            topo_i = load_topo_dxf(next((tmp / f"topo{i}").rglob("*.dxf")))
            topo_i["src"] = Path(z).name
            sc = mercator_scale(topo_i)
            parts.append(scale_part(topo_i, glb_ground_triangles(js, binchunk), sc))
            log(f"export {Path(z).name}: frame {parts[-1][0]['frame'][0]:.0f} x {parts[-1][0]['frame'][1]:.0f} m, "
                f"{len(parts[-1][0]['buildings'])} buildings"
                + (f" (Web Mercator export: scaled by {sc:.4f} to true metres)" if sc != 1.0 else ""))
        zipfile.ZipFile(args.cad).extractall(tmp / "cad")
        cad = load_cad_dxf(next((tmp / "cad").rglob("*.dxf")))
    topo, tri_list, boxes = merge_topos(parts, args.open_buildings)

    W, Hh = topo["frame"]
    log(f"frame {W:.1f} x {Hh:.1f} m")

    # --- heightmap (source coords), then flip to Godot orientation ----------
    hm_src, fake_src = merged_heightmap(tri_list, boxes, W, Hh, GRID_STEP)
    zmin = float(hm_src.min())
    rows, cols = hm_src.shape
    # Godot row r (z increasing south) corresponds to source y = (rows-1-r)*step. Heights are the
    # exports' own: metres above the sea (they agree with the Copernicus model to 0.1 m), so the
    # game's y = 0 is the real sea level.
    hm = hm_src[::-1, :].astype(np.float32)
    fake = fake_src[::-1, :]          # cells no export covers: the elevation model fills them (real_coast)
    log(f"heightmap {cols}x{rows}, height range {zmin:.1f}..{hm.max():.1f} m")
    size_x = (cols - 1) * GRID_STEP
    size_z = (rows - 1) * GRID_STEP
    ox, oz = -size_x / 2, -size_z / 2   # Godot coords of heightmap sample (0,0)
    src_ymax = (rows - 1) * GRID_STEP

    def to_godot(pts):
        pts = np.asarray(pts, dtype=np.float64)
        return np.stack([pts[..., 0] + ox, (src_ymax - pts[..., 1]) + oz], axis=-1)

    # each export's frame in game coordinates (x0, z0, x1, z1): what is real data, for maps
    export_frames = []
    for b in boxes:
        g = to_godot([[b[0], b[1]], [b[2], b[3]]])
        export_frames.append([round(float(g[:, 0].min()), 2), round(float(g[:, 1].min()), 2),
                              round(float(g[:, 0].max()), 2), round(float(g[:, 1].max()), 2)])

    def h_at(gx, gz):
        c = np.clip((np.asarray(gx) - ox) / GRID_STEP, 0, cols - 1.001)
        r = np.clip((np.asarray(gz) - oz) / GRID_STEP, 0, rows - 1.001)
        c0, r0 = np.floor(c).astype(int), np.floor(r).astype(int)
        fc, fr = c - c0, r - r0
        return (hm[r0, c0] * (1 - fc) * (1 - fr) + hm[r0, c0 + 1] * fc * (1 - fr)
                + hm[r0 + 1, c0] * (1 - fc) * fr + hm[r0 + 1, c0 + 1] * fc * fr)

    # --- buildings ------------------------------------------------------------
    heights = np.array(topo["heights"]) if topo["heights"] else np.zeros((0, 3))
    buildings = []
    for i, poly in enumerate(topo["buildings"]):
        if abs(poly_area(poly)) < 4.0:
            continue
        h = None
        if len(heights):
            inside = [k for k in range(len(heights)) if point_in_poly(heights[k, 0], heights[k, 1], poly)]
            if inside:
                h = float(heights[inside[0], 2])
            else:
                c = poly.mean(0)
                d = np.hypot(heights[:, 0] - c[0], heights[:, 1] - c[1])
                if d.min() < 8:
                    h = float(heights[d.argmin(), 2])
        h = h or DEFAULT_BUILDING_HEIGHT
        g = to_godot(poly)
        if poly_area(g) < 0:      # enforce counter-clockwise in Godot XZ (x right, z down)
            g = g[::-1]
        gh = h_at(g[:, 0], g[:, 1])
        buildings.append({
            "id": len(buildings),
            "height": round(h, 2),
            "base": round(float(gh.min()), 3),
            "top_ground": round(float(gh.max()), 3),
            "footprint": [[round(float(x), 3), round(float(z), 3)] for x, z in g],
        })
    log(f"buildings: {len(buildings)} (heights: {sorted(set(b['height'] for b in buildings))[:12]}...)")

    # --- cadmapper alignment & road classes -----------------------------------
    cad_cent = np.array([p.mean(0) for p in cad.get("buildings", []) if len(p) >= 3])
    topo_cent = np.array([p.mean(0) for p in topo["buildings"]])
    cad_roads = {cls: cad.get(layer, []) for cls, layer in
                 (("major", "major_roads"), ("minor", "minor_roads"), ("path", "paths"))}
    aligned = False
    if len(cad_cent) > 20:
        s, R, t, resid, n_inl = align_similarity(cad_cent, topo_cent, lim=6000)   # (the map is 10 km wide: the cadmapper offset is near 4 km)
        log(f"cadmapper alignment: rotation {math.degrees(math.atan2(R[1, 0], R[0, 0])):.2f}°, "
            f"translation ({t[0]:.1f}, {t[1]:.1f}), {n_inl} matched buildings, median residual {resid:.2f} m")
        if resid <= ALIGN_MAX_RESIDUAL and n_inl >= 30:
            aligned = True
            cad_roads = {cls: [s * l @ R.T + t for l in lines] for cls, lines in cad_roads.items()}
        else:
            log("WARNING: alignment rejected; using building density only for sidewalks")
    log("cadmapper roads: " + ", ".join(f"{k}={len(v)}" for k, v in cad_roads.items()))

    # --- roads ----------------------------------------------------------------
    bcent = np.array([np.mean(np.array(b["footprint"]), axis=0) for b in buildings])
    brad = np.array([np.max(np.linalg.norm(np.array(b["footprint"]) - c, axis=1))
                     for b, c in zip(buildings, bcent)])
    bedges = np.array([[p[k], p[(k + 1) % len(p)]] for p in topo["buildings"] for k in range(len(p))]) \
        if topo["buildings"] else np.zeros((0, 2, 2))
    roads, n_sidewalk = [], 0
    class_count = {}
    for axis in topo["axes"]:
        length = float(np.linalg.norm(np.diff(axis, axis=0), axis=1).sum())
        if length < 1.0:
            continue
        samples = resample(axis, 3.0)
        # class from cadmapper
        cls = "unknown"
        if aligned:
            best = {}
            for c, lines in cad_roads.items():
                if not lines:
                    continue
                d = np.min([polyline_dist(samples, l) for l in lines], axis=0)
                best[c] = float(np.mean(d <= CLASS_MATCH_DIST))
            if best:
                c, frac = max(best.items(), key=lambda kv: kv[1])
                if frac >= 0.4:
                    cls = c
        class_count[cls] = class_count.get(cls, 0) + 1
        # building density along the road (decides sidewalks for unclassified roads)
        g = to_godot(axis)
        near = 0
        if len(bcent):
            d = np.full(len(bcent), np.inf)
            for a, b in zip(g[:-1], g[1:]):
                d = np.minimum(d, seg_dist(bcent, a, b))
            near = int(np.sum(d - brad <= DEFAULT_WIDTH["minor"] / 2 + SIDEWALK_SEARCH_DIST))
        density = near / max(length, 25.0) * 100.0
        # nominal width by class (topoexport's own road outlines are a uniform ~3 m, too narrow)
        width = DEFAULT_WIDTH[cls]
        if cls == "unknown":
            width = DEFAULT_WIDTH["minor"] if density >= SIDEWALK_BUILDINGS_PER_100M else SPARSE_ROAD_WIDTH
        sidewalk = cls != "path" and (cls == "major" or density >= SIDEWALK_BUILDINGS_PER_100M)
        # never let the road (plus sidewalks) run into buildings: clearance to the nearest wall
        clear = np.inf
        if len(bedges):
            inner = samples[1:-1] if len(samples) > 4 else samples
            dd = np.full(len(inner), np.inf)
            for k in range(0, len(bedges), 4096):
                ea, eb = bedges[k:k + 4096, 0], bedges[k:k + 4096, 1]
                ab = eb - ea
                tt = np.clip((((inner[:, None, :] - ea[None]) * ab[None]).sum(-1)) / np.maximum((ab ** 2).sum(-1), 1e-9)[None], 0, 1)
                proj = ea[None] + tt[..., None] * ab[None]
                dd = np.minimum(dd, np.linalg.norm(inner[:, None, :] - proj, axis=-1).min(1))
            clear = float(np.percentile(dd, CLEARANCE_PERCENTILE))
        if sidewalk and 2 * clear - 2 * SIDEWALK_WIDTH - 0.4 < max(MIN_SIDEWALK_ROAD_WIDTH, width * 0.7):
            sidewalk = False     # no room for sidewalks here
        room = 2 * clear - (2 * SIDEWALK_WIDTH if sidewalk else 0) - 0.4
        width = float(max(MIN_ROAD_WIDTH, min(width, room)))
        n_sidewalk += sidewalk
        gh = h_at(g[:, 0], g[:, 1])
        roads.append({
            "id": len(roads),
            "class": cls,
            "width": round(width, 2),
            "sidewalk": bool(sidewalk),
            "sidewalk_width": SIDEWALK_WIDTH if sidewalk else 0.0,
            "building_density": round(density, 2),
            "points": [[round(float(x), 3), round(float(y), 3), round(float(z), 3)]
                       for (x, z), y in zip(g, gh)],
        })
    log(f"roads: {len(roads)} axes, classes {class_count}, sidewalks on {n_sidewalk}")

    # --- trees ------------------------------------------------------------------
    trees = []
    for x, y, trunk, crown in topo["trees"]:
        gx, gz = to_godot([[x, y]])[0]
        trees.append({"pos": [round(float(gx), 3), round(float(h_at(gx, gz)), 3), round(float(gz), 3)],
                      "trunk": trunk, "crown": crown})
    log(f"trees: {len(trees)}")

    green = [[[round(float(x), 3), round(float(z), 3)] for x, z in to_godot(p)] for p in topo["green"]]
    log(f"green areas: {len(green)}")

    buildings = drop_overlapping(buildings)

    # --- OpenStreetMap: landmarks, POI names, street and district names ----------
    landmarks = {"areas": [], "points": [], "places": []}
    # to_godot reads ox / oz, which the coast step below moves (it pads the heightmap): a copy
    # fixed to the world frame for the OSM ground step at the end
    to_godot_fixed = (lambda o_x, o_z: lambda pts: np.stack(
        [np.asarray(pts, np.float64)[..., 0] + o_x, (src_ymax - np.asarray(pts, np.float64)[..., 1]) + o_z], axis=-1))(ox, oz)
    if Path(args.osm).exists():
        import osm_landmarks
        landmarks = osm_landmarks.apply(args.osm, topo["buildings"], to_godot, h_at, buildings, roads,
                                        lambda a, b, **kw: align_similarity(a, b, centred=True, **kw), log, sections_csv=args.open_buildings) or landmarks
        # nothing may stand on a pitch or in a pool (stray footprints, mapped trees)
        from osm_landmarks import point_in_poly as _pip
        open_areas = [a["polygon"] for a in landmarks["areas"] if a["kind"] in ("pitch", "pool")]
        def blocked(p):
            return any(_pip(p, poly) for poly in open_areas)
        n0, t0 = len(buildings), len(trees)
        buildings = [b for b in buildings if not blocked(np.mean(np.array(b["footprint"]), axis=0))]
        for i, b in enumerate(buildings):
            b["id"] = i
        trees = [t for t in trees if not blocked((t["pos"][0], t["pos"][2]))]
        log(f"removed {n0 - len(buildings)} buildings and {t0 - len(trees)} trees standing on pitches/pools")
        # the real roads across the ground no export covers (the road to Pedra de Lume)
        _al = getattr(sys.modules.get("osm_landmarks"), "ALIGN", None)
        if _al is not None:
            import osm_gap_roads
            _R, _T = _al
            osm_gap_roads.apply(args.osm, lambda p: to_godot(np.asarray(p, np.float64).reshape(-1, 2) @ _R.T + _T),
                                fake, ox, oz, GRID_STEP, h_at, roads, DEFAULT_WIDTH, SPARSE_ROAD_WIDTH, log)
    else:
        log(f"no OSM file at {args.osm} (run tools/fetch_osm.py); skipping landmarks")

    # CONVERT_CHECKPOINT=<file>: save the state here; CONVERT_RESUME=<file> starts from it (the
    # export merge, buildings, roads and OSM above take most of the 40 minutes)
    state = {"hm": hm, "fake": fake, "ox": ox, "oz": oz, "size_x": size_x, "size_z": size_z,
             "buildings": buildings, "roads": roads, "trees": trees, "green": green, "landmarks": landmarks,
             "aligned": aligned, "export_frames": export_frames, "topo_zips": topo_zips, "zmin": zmin,
             "src_ymax": src_ymax, "align": getattr(sys.modules.get("osm_landmarks"), "ALIGN", None),
             "osm": args.osm, "island_osm": args.island_osm, "out": str(out)}
    if os.environ.get("CONVERT_CHECKPOINT"):
        import pickle
        with open(os.environ["CONVERT_CHECKPOINT"], "wb") as fh:
            pickle.dump(state, fh, protocol=pickle.HIGHEST_PROTOCOL)
        log(f"checkpoint: {os.environ['CONVERT_CHECKPOINT']}")
    finish(state)


def finish(S):
    """The whole island, the real coast and everything after (see main)."""
    import osm_landmarks
    osm_landmarks.ALIGN = S["align"]
    hm, fake, ox, oz, size_x, size_z = S["hm"], S["fake"], S["ox"], S["oz"], S["size_x"], S["size_z"]
    buildings, roads, trees, green, landmarks = S["buildings"], S["roads"], S["trees"], S["green"], S["landmarks"]
    aligned, export_frames, topo_zips, zmin = S["aligned"], S["export_frames"], S["topo_zips"], S["zmin"]
    out = Path(S["out"])
    args = argparse.Namespace(osm=S["osm"], island_osm=S["island_osm"])
    ox0, oz0, src_ymax = S["ox"], S["oz"], S["src_ymax"]
    to_godot_fixed = lambda pts: np.stack([np.asarray(pts, np.float64)[..., 0] + ox0,
                                           (src_ymax - np.asarray(pts, np.float64)[..., 1]) + oz0], axis=-1)
    # --- the whole island (tools/island_base.py) and the real coast (tools/real_coast.py) -------
    import island_base
    import real_coast
    import seabed
    osm_align = getattr(sys.modules.get("osm_landmarks"), "ALIGN", None)
    if osm_align is None:
        raise SystemExit("the OSM alignment failed: the island can't be placed (see the log above)")
    R_, T_ = osm_align
    to_game = lambda p: to_godot_fixed(np.asarray(p, np.float64).reshape(-1, 2) @ R_.T + T_)
    probe = np.array([[0.0, 0.0], [1000.0, 0.0], [0.0, 1000.0]])
    import osm_roads
    osm_to_game = osm_roads.fit_affine(probe, to_game(probe)).tolist()
    osm_head = Path(args.osm).read_text(errors="ignore")[:2000]
    bnd = {k: float(v) for k, v in re.findall(r'(minlat|minlon|maxlat|maxlon)="([-0-9.]+)"', osm_head)}
    geo = island_base.Geo(osm_to_game, (bnd["minlat"] + bnd["maxlat"]) / 2, (bnd["minlon"] + bnd["maxlon"]) / 2)
    rect = real_coast.core_rect(ox, oz, size_x, size_z, GRID_STEP)
    base = island_base.build(args.island_osm, geo, rect, log)
    base["heights"] = seabed.apply(base["heights"], base["origin"], base["step"], 0.0, None, log,
                                   only=base["ocean"].astype(np.float32))
    hm, (ox, oz), (size_x, size_z), buildings, roads, trees, green, coast, coast_mask, core_land = real_coast.apply(
        hm, fake, ox, oz, GRID_STEP, base, rect, buildings, roads, trees, landmarks, green, log)
    del fake
    rows, cols = hm.shape
    if landmarks.get("areas"):
        osm_landmarks.refit_pitches(landmarks, roads, buildings, log)

    # --- Morro Curral: rugged rock and cliff bands, also on its seaward slopes --------------
    import mountain
    peaks = [p["pos"] for p in landmarks.get("places", []) if p.get("type") in ("peak", "volcano")]
    if peaks:
        peak = peaks[0]
    else:
        r_, c_ = np.unravel_index(hm.argmax(), hm.shape)
        peak = [ox + c_ * GRID_STEP, oz + r_ * GRID_STEP]
    rock_mask = mountain.apply(hm, (ox, oz), GRID_STEP, peak, buildings, roads, log)
    # buildings and trees stand on protected ground, but keep their heights exact
    for b in buildings:
        g = np.array(b["footprint"])
        gh = h_grid(hm, ox, oz, g[:, 0], g[:, 1])
        b["base"], b["top_ground"] = round(float(gh.min()), 3), round(float(gh.max()), 3)

    # --- town details: house heights, alley walls, the wall along the summit road ----------
    import town
    town.storeys(buildings, {}, log)
    hg = lambda x, z: float(h_grid(hm, ox, oz, x, z))
    walls = town.alley_walls(buildings, roads, hg, log) + town.summit_wall(roads, peak, hg, log)

    # --- the development islets (gym, zoo, museum, range), one off each tip of the island ------
    import islands as islands_mod
    islands, patches = islands_mod.apply(base, landmarks, log)
    # the island's named places off the core (Santa Maria, Murdeira...): zone names out there
    core_r = (ox, oz, ox + size_x, oz + size_z)
    landmarks["island_places"] = [
        {"name": t["name"], "type": t["place"], "pos": [round(x, 1), round(z, 1)]}
        for t, (x, z) in base["places"]
        if t.get("place") in ("town", "village", "hamlet", "suburb", "neighbourhood", "locality")
        and not (core_r[0] <= x <= core_r[2] and core_r[1] <= z <= core_r[3])]
    log(f"island places off the core: {', '.join(p_['name'] for p_ in landmarks['island_places'])}")

    # --- OpenStreetMap ground: the airport levelled in, land cover masks -------------------
    airport, cover_a, cover_b = None, None, None
    if osm_align is not None:
        import osm_ground
        airport, cover_a, cover_b = osm_ground.apply(args.osm, osm_align, to_godot_fixed, hm, ox, oz, GRID_STEP,
                                                     buildings, trees, roads, h_grid, log, coast=coast_mask)

    # road ends that stop short of the road they meet are carried on to touch it
    import road_snap
    road_snap.snap(roads, buildings, log=log)

    # one-way streets, lanes, surface (what gets painted), roundabouts, zebra crossings from OSM
    osm_roads.apply(args.osm, to_game, roads, log=log)

    # --- write ---------------------------------------------------------------
    (out / "heightmap.bin").write_bytes(hm.astype("<f4").tobytes())
    meta = {"cols": cols, "rows": rows, "step": GRID_STEP, "origin": [ox, oz],
            "size": [size_x, size_z], "source_zmin": zmin, "max_height": float(hm.max()),
            "cadmapper_aligned": aligned, "export_frames": export_frames,
            "export_names": [Path(z).stem.replace("topoexport-", "") for z in topo_zips],
            "osm_to_game": osm_to_game,
            "base": {"cols": base["cols"], "rows": base["rows"], "step": base["step"], "origin": list(base["origin"])},
            "patches": [{"name": p_["name"], "origin": p_["origin"], "cols": p_["cols"], "rows": p_["rows"],
                         "step": p_["step"]} for p_ in patches]}
    (out / "meta.json").write_text(json.dumps(meta, indent=1))
    (out / "buildings.json").write_text(json.dumps(buildings))
    (out / "roads.json").write_text(json.dumps(roads))
    (out / "trees.json").write_text(json.dumps(trees))
    (out / "green_areas.json").write_text(json.dumps(green))
    (out / "landmarks.json").write_text(json.dumps(landmarks, ensure_ascii=False))
    (out / "coast.json").write_text(json.dumps(coast, ensure_ascii=False))
    (out / "walls.json").write_text(json.dumps(walls))
    (out / "islands.json").write_text(json.dumps(islands, ensure_ascii=False))
    write_mask(out / "coast_mask.png", coast_mask)
    island_base.write(base, out, log)
    for p_ in patches:
        (out / f"patch_{p_['name']}.bin").write_bytes(p_["heights"].astype("<f4").tobytes())
    island_base.write_overview(base, out / "island_map.png", roads, islands, log)

    def h_world(x, z):
        x, z = np.asarray(x, float), np.asarray(z, float)
        inside = (x >= ox) & (x <= ox + size_x) & (z >= oz) & (z <= oz + size_z)
        return np.where(inside, h_grid(hm, ox, oz, x, z), island_base.sample(base, x, z))
    iroads = island_base.island_roads(base, export_frames, roads, h_world, log)
    (out / "island_roads.json").write_text(json.dumps(iroads, ensure_ascii=False))
    write_mask(out / "rock_mask.png", rock_mask)
    if cover_a is not None:
        osm_ground.write_rgba(out / "landcover_a.png", cover_a)
        osm_ground.write_rgba(out / "landcover_b.png", cover_b)
    if airport is not None:
        (out / "airport.json").write_text(json.dumps(airport, ensure_ascii=False))
    write_green_mask(out / "green_mask.png", meta, green)
    write_debug_png(out / "debug_layout.png", hm, meta, buildings, roads, trees, green)
    log(f"wrote {out}")
    if out.resolve() == (Path(__file__).resolve().parent.parent / "data" / "espargos"):
        import districts     # neighbourhoods + fictional street names on top of the output
        sys.argv = sys.argv[:1]
        districts.main()


BUILDING_OVERLAP = 0.25   # two footprints sharing this much of the smaller one: the same building twice


def drop_overlapping(buildings):
    """Along a seam one export holds a building cut in half by its frame and the next export the
    whole one; both survive the merge and stand inside each other. Keep the bigger of any two
    footprints that overlap by more than BUILDING_OVERLAP of the smaller one."""
    from shapely.geometry import Polygon
    from shapely.strtree import STRtree
    polys = [Polygon(b["footprint"]).buffer(0) for b in buildings]
    tree = STRtree(polys)
    drop = set()
    order = sorted(range(len(polys)), key=lambda i: -polys[i].area)
    for i in order:
        if i in drop:
            continue
        for j in tree.query(polys[i]):
            j = int(j)
            if j == i or j in drop:
                continue
            small = min(polys[i].area, polys[j].area)
            if small > 0 and polys[i].intersection(polys[j]).area > BUILDING_OVERLAP * small:
                drop.add(j if polys[j].area <= polys[i].area else i)
    kept = [b for k, b in enumerate(buildings) if k not in drop]
    for k, b in enumerate(kept):
        b["id"] = k
    log(f"buildings: {len(drop)} dropped that stood inside another (the same building from two exports)")
    return kept


def h_grid(hm, ox, oz, gx, gz):
    rows, cols = hm.shape
    c = np.clip((np.asarray(gx) - ox) / GRID_STEP, 0, cols - 1.001)
    r = np.clip((np.asarray(gz) - oz) / GRID_STEP, 0, rows - 1.001)
    c0, r0 = np.floor(c).astype(int), np.floor(r).astype(int)
    fc, fr = c - c0, r - r0
    return (hm[r0, c0] * (1 - fc) * (1 - fr) + hm[r0, c0 + 1] * fc * (1 - fr)
            + hm[r0 + 1, c0] * (1 - fc) * fr + hm[r0 + 1, c0 + 1] * fc * fr)


def write_mask(path, mask):
    """L8 mask from a 0..1 array on the heightmap grid (row = Godot z), softened."""
    from PIL import Image, ImageFilter
    Image.fromarray((np.clip(mask, 0, 1) * 255).astype(np.uint8), "L").filter(ImageFilter.GaussianBlur(1.0)).save(path)


def write_green_mask(path, meta, green):
    """L8 mask, one pixel per heightmap sample (row = Godot z), white inside green areas, softened."""
    from PIL import Image, ImageDraw, ImageFilter
    ox, oz = meta["origin"]
    img = Image.new("L", (meta["cols"], meta["rows"]), 0)
    dr = ImageDraw.Draw(img)
    for g in green:
        dr.polygon([((x - ox) / meta["step"], (z - oz) / meta["step"]) for x, z in g], fill=255)
    img.filter(ImageFilter.GaussianBlur(1.5)).save(path)


def write_debug_png(path, hm, meta, buildings, roads, trees, green):
    try:
        from PIL import Image, ImageDraw
    except ImportError:
        return
    ox, oz = meta["origin"]
    shade = ((hm - hm.min()) / max(np.ptp(hm), 1) * 120 + 100).astype(np.uint8)
    img = Image.fromarray(np.stack([shade, shade * 0 + shade, (shade * 0.85).astype(np.uint8)], -1), "RGB")
    dr = ImageDraw.Draw(img)

    def px(p):
        return ((p[0] - ox) / meta["step"], (p[1] - oz) / meta["step"])
    for g in green:
        dr.polygon([px(p) for p in g], fill=(120, 180, 100))
    for r in roads:
        col = {"major": (230, 60, 60), "minor": (80, 80, 80), "path": (160, 120, 60)}.get(r["class"], (40, 40, 160))
        pts = [px((p[0], p[2])) for p in r["points"]]
        if r["sidewalk"]:
            dr.line(pts, fill=(255, 255, 255), width=int(r["width"] + 2 * r["sidewalk_width"]))
        dr.line(pts, fill=col, width=max(1, int(r["width"])))
    for b in buildings:
        dr.polygon([px(p) for p in b["footprint"]], fill=(200, 140, 90), outline=(90, 50, 30))
    for t in trees:
        x, y = px((t["pos"][0], t["pos"][2]))
        dr.ellipse([x - 2, y - 2, x + 2, y + 2], fill=(0, 110, 0))
    img.save(path)


if __name__ == "__main__":
    main()
