# Adds the current map as a new scan to the "Sal in Salandreas" page data (data.json).
# Usage: python3 scan_new.py DATA_DIR ID LABEL DATE NOTE
import json, math, base64, io, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
D, sid, label, date, note = sys.argv[1:6]
A = np.array(json.load(open("georef_affine.json"))["A"])          # v0.18 game (x, z, 1) -> (lat, lon)
def g2ll(P): P = np.atleast_2d(P); return np.c_[P, np.ones(len(P))] @ A
Ainv = np.linalg.inv(np.r_[A.T, [[0, 0, 1]]])                     # (lat, lon, 1) -> (x, z, 1)
cur_c = np.array([np.mean(b["footprint"], 0) for b in json.load(open("v0.18.0/buildings.json"))])

def offset_to_v18(blds):
    c = np.array([np.mean(b["footprint"], 0) for b in blds])
    diffs = (cur_c[None, :, :] - c[:, None, :]).reshape(-1, 2)
    H, xe, ye = np.histogram2d(diffs[:, 0], diffs[:, 1], bins=[np.arange(-3000, 3000, 2.0)] * 2)
    i, j = np.unravel_index(H.argmax(), H.shape)
    o = np.array([(xe[i] + xe[i + 1]) / 2, (ye[j] + ye[j + 1]) / 2])
    for _ in range(3):
        q = c + o
        d2 = ((q[:, None, :] - cur_c[None, :, :]) ** 2).sum(-1)
        nn = cur_c[d2.argmin(1)]
        good = np.sqrt(d2.min(1)) < 3.0
        o = o + np.median(nn[good] - q[good], 0)
    return o, int(good.sum())

meta = json.load(open(f"{D}/meta.json"))
ox, oz = meta["origin"]; step = meta["step"]; cols, rows = meta["cols"], meta["rows"]
blds = json.load(open(f"{D}/buildings.json")); roads = json.load(open(f"{D}/roads.json"))
off, matched = offset_to_v18(blds)
hm = np.fromfile(f"{D}/heightmap.bin", np.float32).reshape(rows, cols)
sea = json.load(open(f"{D}/coast.json"))["sea_level"]
coast = np.asarray(Image.open(f"{D}/coast_mask.png")) > 127
land = hm > sea + 0.05
# since v0.25 the whole island (tools/island_base.py): an 8 m base round the core, land and sea
# from the OSM coastline (the crater floor below the sea is land), heights from the open
# elevation model wherever no export reaches
base = meta.get("base")
if base:
    bo = np.array(base["origin"]); bs = base["step"]; bc, br = base["cols"], base["rows"]
    ocean = np.asarray(Image.open(f"{D}/ocean_mask.png")) > 127
    def ocean_at(x, z):
        c = np.clip(np.round((x - bo[0]) / bs).astype(int), 0, bc - 1)
        r = np.clip(np.round((z - bo[1]) / bs).astype(int), 0, br - 1)
        return ocean[r, c]
    land = ~ocean_at(ox + np.arange(cols)[None, :] * step, oz + np.arange(rows)[:, None] * step)
    coast[:] = False
rock = np.asarray(Image.open(f"{D}/rock_mask.png")) > 127
def raster(polys, width=0):
    im = Image.new("L", (cols, rows)); d = ImageDraw.Draw(im)
    for poly in polys:
        pts = [((x - ox) / step, (z - oz) / step) for x, z in poly]
        if width: d.line(pts, fill=255, width=width)
        else: d.polygon(pts, fill=255)
    return np.asarray(im) > 0
bld = raster([b["footprint"] for b in blds])
rd = raster([[(p[0], p[2]) if len(p) == 3 else p for p in r["points"]] for r in roads], 2)
near_b = np.asarray(Image.fromarray((bld * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(25))) > 0
yy, xx = np.mgrid[0:rows, 0:cols]; gx = ox + xx * step; gz = oz + yy * step
isl = np.zeros((rows, cols), bool)
for i in json.load(open(f"{D}/islands.json"))["islands"]:
    c = i["center"]; r_ = i["radii"]
    isl |= (((gx - c[0]) / r_[0]) ** 2 + ((gz - c[1]) / r_[1]) ** 2) < 1.15
tier = np.zeros((rows, cols), np.uint8)
real = land & ~coast & ~isl
tier[land] = 1; tier[real] = 3; tier[real & rock] = 2; tier[real & near_b] = 4
tier[bld & real] = 5; tier[rd & real & (tier < 5)] = 6
if "export_frames" in meta:
    inexp = np.zeros((rows, cols), bool)
    for x0, z0, x1, z1 in meta["export_frames"]:
        inexp |= (gx >= x0) & (gx <= x1) & (gz >= z0) & (gz <= z1)
    tier[(tier >= 2) & ~inexp] = 7 if base else 1
if base:
    tier[land & ~isl & (tier == 1)] = 7
km2 = lambda m: round(float(m.sum()) * step * step / 1e6, 2)
real_t = (tier >= 2) & (tier <= 6)
open_km2 = km2(tier == 7)
sea_km2 = km2(tier == 0)
size = meta["size"]
if base:
    # the island round the core, on the base grid
    bx = bo[0] + np.arange(bc) * bs; bz = bo[1] + np.arange(br) * bs
    outside = ~((bx[None, :] >= ox) & (bx[None, :] <= ox + meta["size"][0]) & (bz[:, None] >= oz) & (bz[:, None] <= oz + meta["size"][1]))
    open_km2 = round(open_km2 + float((~ocean & outside).sum()) * bs * bs / 1e6, 2)
    sea_km2 = round(sea_km2 + float((ocean & outside).sum()) * bs * bs / 1e6, 2)
    size = [(bc - 1) * bs, (br - 1) * bs]
stats = {"real_km2": km2(real_t), "town_km2": km2((tier >= 4) & (tier <= 6)), "invented_km2": km2(tier == 1),
         "open_km2": open_km2,
         "sea_km2": sea_km2, "buildings": len(blds), "frame": [round(size[0] / 1000, 2), round(size[1] / 1000, 2)],
         "road_km": round(sum(np.sum(np.hypot(*np.diff(np.array([(p[0], p[-1]) for p in r["points"]]), axis=0).T)) for r in roads) / 1000, 1)}
ex0, ez0 = (bo if base else (ox, oz))
fr = np.array([[ex0, ez0], [ex0 + size[0], ez0], [ex0 + size[0], ez0 + size[1]], [ex0, ez0 + size[1]]]) + off
edge = g2ll(fr)
d = json.load(open("old_data.json"))
(la0, lo0), (la1, lo1) = d["detail"]["bounds"]
m = 0.002
la0 = min(la0, edge[:, 0].min() - m); la1 = max(la1, edge[:, 0].max() + m)
lo0 = min(lo0, edge[:, 1].min() - m); lo1 = max(lo1, edge[:, 1].max() + m)
OW = 1400; OH = int(OW * (la1 - la0) * 110574 / ((lo1 - lo0) * 111320 * math.cos(math.radians(la0))))
LAT, LON = np.meshgrid(np.linspace(la1, la0, OH), np.linspace(lo0, lo1, OW), indexing="ij")
G = (np.stack([LAT, LON, np.ones_like(LAT)], -1) @ Ainv.T)[..., :2] - off
ci = np.floor((G[..., 0] - ox) / step).astype(int); ri = np.floor((G[..., 1] - oz) / step).astype(int)
inside = (ci >= 0) & (ci < cols) & (ri >= 0) & (ri < rows)
T = np.full((OH, OW), 255, np.uint8)
if base:
    bci = np.round((G[..., 0] - bo[0]) / bs).astype(int); bri = np.round((G[..., 1] - bo[1]) / bs).astype(int)
    bin_ = (bci >= 0) & (bci < bc) & (bri >= 0) & (bri < br)
    T[bin_] = np.where(ocean[bri[bin_], bci[bin_]], 0, 7)
    for i in json.load(open(f"{D}/islands.json"))["islands"]:
        c = i["center"]; r_ = i["radii"]
        T[bin_ & ((((G[..., 0] - c[0]) / r_[0]) ** 2 + ((G[..., 1] - c[1]) / r_[1]) ** 2) < 1.15)] = 1
T[inside] = tier[ri[inside], ci[inside]]
COL = {0: (38, 110, 200, 70), 1: (160, 60, 220, 140), 2: (150, 80, 40, 170), 3: (255, 180, 0, 115),
       4: (240, 90, 40, 120), 5: (122, 44, 0, 235), 6: (60, 60, 66, 200), 7: (47, 163, 138, 120)}
rgba = np.zeros((OH, OW, 4), np.uint8)
for k, c in COL.items(): rgba[T == k] = c
Image.fromarray(rgba, "RGBA").save(f"preview_{sid}.png")
buf = io.BytesIO(); Image.fromarray(rgba, "RGBA").save(buf, "PNG", optimize=True)
frames_ll = [g2ll(np.array([[x0, z0], [x1, z0], [x1, z1], [x0, z1]]) + off).round(6).tolist() for x0, z0, x1, z1 in meta.get("export_frames", [])]
scan = {"id": sid, "label": label, "date": date, "note": note, "stats": stats, "edge": edge.round(6).tolist(),
        "img": "data:image/png;base64," + base64.b64encode(buf.getvalue()).decode(), "bounds": [[la0, lo0], [la1, lo1]],
        "frames": frames_ll}
d["scans"] = [s for s in d["scans"] if s["id"] != sid] + [scan]
# islets and bridges of today's map
isj = json.load(open(f"{D}/islands.json"))
d["islets"] = []
for i in isj["islands"]:
    a = np.linspace(0, 2 * np.pi, 48, endpoint=False)
    pts = np.c_[i["center"][0] + np.cos(a) * i["radii"][0], i["center"][1] + np.sin(a) * i["radii"][1]] + off
    d["islets"].append({"name": i.get("name", "islet"), "kind": i.get("kind", ""), "pts": g2ll(pts).round(6).tolist()})
d["bridges"] = []
for b in isj.get("bridges", []):
    pa = b.get("a"); pb = b.get("b")
    if isinstance(pa, dict): pa = [pa["x"], pa["z"]]; pb = [pb["x"], pb["z"]]
    elif pa is not None and len(pa) == 3: pa = pa[:2]; pb = pb[:2]      # [x, z, height]
    if pa is not None:
        d["bridges"].append({"name": b.get("name", "bridge"), "pts": g2ll(np.array([pa, pb], float) + off).round(6).tolist()})
json.dump(d, open("data_new.json", "w"), separators=(",", ":"))
print(sid, "offset", off.round(2), "matched", matched, stats, "frames", len(frames_ll))
for f in frames_ll: print("  frame lat %.5f..%.5f lon %.5f..%.5f" % (min(p[0] for p in f), max(p[0] for p in f), min(p[1] for p in f), max(p[1] for p in f)))
