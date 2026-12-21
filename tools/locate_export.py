#!/usr/bin/env python3
"""Find where a topoexport lies on Sal, for exports too sparse for the converter to place itself.

    tools/.venv/bin/python tools/locate_export.py CACHE_DIR EXPORT_ZIP [EXPORT_ZIP...]

Cross-correlates the export's roads and building centroids with every OSM road and Google Open
Buildings footprint on the island (5 m grid, FFT) and prints the five best places as the
export's south-west and north-east corners. A clear winner (score far above the second) goes
into PLACE_HINTS in convert_maps.py as (lat, lon) of the south-west corner. CACHE_DIR holds:
  ob_095.csv.gz   https://storage.googleapis.com/open-buildings-data/v3/polygons_s2_level_4_gzip/095_buildings.csv.gz
  osm_roads.json  Overpass: [out:json];way["highway"](16.57,-23.01,16.87,-22.86);out geom;
Checked on the two airport exports already placed: within about 20 m.
"""
import os, sys, json, gzip, csv, io, re, math, zipfile, tempfile
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
sys.path.insert(0, str(Path(__file__).resolve().parent))
import convert_maps as cm
HERE = Path(sys.argv[1])
LAT0, LON0 = 16.72, -22.94
MLAT = 110574.0; MLON = 111320.0 * math.cos(math.radians(LAT0))
def ll2m(lat, lon): return (np.asarray(lon) - LON0) * MLON, (np.asarray(lat) - LAT0) * MLAT
def m2ll(x, y): return LAT0 + y / MLAT, LON0 + x / MLON
RES = 5.0
X0, Y0 = ll2m(16.57, -23.01); X1, Y1 = ll2m(16.87, -22.86)
W = int((X1 - X0) / RES); H = int((Y1 - Y0) / RES)
def px(x, y): return ((np.asarray(x) - X0) / RES, (Y1 - np.asarray(y)) / RES)   # row 0 = north
# island rasters
roads = Image.new("L", (W, H)); d = ImageDraw.Draw(roads)
for e in json.load(open(HERE / "osm_roads.json"))["elements"]:
    g = e.get("geometry")
    if not g: continue
    xs, ys = ll2m([p["lat"] for p in g], [p["lon"] for p in g]); u, v = px(xs, ys)
    d.line(list(zip(u, v)), fill=255, width=2)
blds = Image.new("L", (W, H)); db = ImageDraw.Draw(blds)
csv.field_size_limit(10 ** 9)
with gzip.open(HERE / "ob_095.csv.gz", "rt") as f:
    r = csv.reader(f); hdr = next(r); gi = hdr.index("geometry")
    for row in r:
        n = re.findall(r"-?\d+\.\d+", row[gi][:60])
        if len(n) < 2: continue
        lon, lat = float(n[0]), float(n[1])
        if not (16.57 < lat < 16.87 and -23.01 < lon < -22.86): continue
        u, v = px(*ll2m(lat, lon)); db.ellipse([u - 1, v - 1, u + 1, v + 1], fill=255)
blur = lambda im, r: np.asarray(im.filter(ImageFilter.GaussianBlur(r)), np.float32) / 255.0
R_isl, B_isl = blur(roads, 1.6), blur(blds, 1.2)
F = lambda a: np.fft.rfft2(a - a.mean())
FR, FB = F(R_isl), F(B_isl)
for z in sys.argv[2:]:
    with tempfile.TemporaryDirectory() as tmp:
        zipfile.ZipFile(z).extractall(tmp)
        topo = cm.load_topo_dxf(next(Path(tmp).rglob("*.dxf")))
    s = cm.mercator_scale(topo)
    fw, fh = topo["frame"][0] * s, topo["frame"][1] * s
    tw, th = int(fw / RES) + 1, int(fh / RES) + 1
    tr = Image.new("L", (tw, th)); dt = ImageDraw.Draw(tr)
    for a in topo["axes"]:
        a = np.asarray(a) * s
        dt.line([(x / RES, (fh - y) / RES) for x, y in a], fill=255, width=2)
    tb = Image.new("L", (tw, th)); dtb = ImageDraw.Draw(tb)
    for p in topo["buildings"]:
        c = np.asarray(p).mean(0) * s; u, v = c[0] / RES, (fh - c[1]) / RES
        dtb.ellipse([u - 1, v - 1, u + 1, v + 1], fill=255)
    TR, TB = blur(tr, 1.6), blur(tb, 1.2)
    def corr(Fisl, T):
        P = np.zeros((H, W), np.float32); P[:th, :tw] = T - T.mean() * (T.sum() > 0)
        return np.fft.irfft2(Fisl * np.conj(np.fft.rfft2(P)), s=(H, W)) / (np.sqrt((T ** 2).sum()) + 1e-6)
    cr = corr(FR, TR); cb = corr(FB, TB) if len(topo["buildings"]) else 0
    sc = cr / (cr.std() + 1e-9) + (0.7 * cb / (cb.std() + 1e-9) if len(topo["buildings"]) else 0)
    sc[H - th:, :] = -1e9; sc[:, W - tw:] = -1e9
    best = []
    s2 = sc.copy()
    for k in range(5):
        i, j = np.unravel_index(np.argmax(s2), s2.shape)
        best.append((float(s2[i, j]), i, j))
        s2[max(0, i - 60):i + 60, max(0, j - 60):j + 60] = -1e9
    print(Path(z).name, f"{len(topo['buildings'])} buildings, {len(topo['axes'])} roads, frame {fw:.0f} x {fh:.0f} m")
    for v_, i, j in best:
        # top-left of the template at (row i, col j): the export's south-west corner is at row i+th
        x_sw = X0 + j * RES; y_sw = Y1 - (i + th) * RES
        la, lo = m2ll(x_sw, y_sw); la2, lo2 = m2ll(x_sw + fw, y_sw + fh)
        print(f"   score {v_:6.2f}  SW corner lat {la:.5f} lon {lo:.5f}  .. NE lat {la2:.5f} lon {lo2:.5f}")
