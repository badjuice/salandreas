"""Where on Sal is a topoexport? Its ground is matched to the Copernicus GLO-30 elevation model
(30 m, open data) by normalised cross-correlation over the whole island. Prints the best south-
west corners (lat, lon) for convert_maps.PLACE_HINTS. Sure where the ground has some relief: on
Pedra de Lume it found the corner within 15 m (correlation 0.996, next best 0.93).

  tools/.venv/bin/python tools/locate_dem.py ZIP...

The tile goes in ~/.cache/salandreas/dem/ (once):
  https://copernicus-dem-30m.s3.amazonaws.com/Copernicus_DSM_COG_10_N16_00_W023_00_DEM/Copernicus_DSM_COG_10_N16_00_W023_00_DEM.tif
"""
import sys, math, zipfile, tempfile
from pathlib import Path
import numpy as np
from PIL import Image
sys.path.insert(0, str(Path(__file__).resolve().parent))
import convert_maps as cm
dem = np.array(Image.open(Path.home() / '.cache/salandreas/dem/Copernicus_DSM_COG_10_N16_00_W023_00_DEM.tif'))
# tile: lat 17 (row 0) .. 16, lon -23 (col 0) .. -22, 1" pixels; Sal window (its west tip is
# about -22.99, inside the tile)
P = 1 / 3600
r_a, r_b = int((17 - 16.88) / P), int((17 - 16.56) / P)
c_a, c_b = 0, int((23 - 22.85) / P)
D = dem[r_a:r_b, c_a:c_b].astype(np.float64)
lat0 = 16.72
mx = 111320 * math.cos(math.radians(lat0)) * P     # m per pixel east
my = 110574 * P                                     # m per pixel north
def export_grid(zpath):
    z = zipfile.ZipFile(zpath)
    with tempfile.TemporaryDirectory() as td:
        tmp = Path(td) / 'g.glb'
        tmp.write_bytes(z.read('topoexport_3D_modeling.glb'))
        js, b = cm.load_glb(tmp)
    tris = cm.glb_ground_triangles(js, b)
    s = math.cos(math.radians(lat0))               # web-mercator metres -> ground metres
    tris = tris.copy(); tris[..., :2] -= tris[..., :2].reshape(-1, 2).min(0); tris[..., :2] *= s
    w, h = tris[..., 0].max(), tris[..., 1].max()
    hm = cm.rasterize_heightmap(tris, w, h, 5.0)   # rows: y north from 0
    nx, ny = int(w / mx), int(h / my)
    E = np.zeros((ny, nx))
    for j in range(ny):
        for i in range(nx):
            E[j, i] = hm[int(j * my / 5):int((j + 1) * my / 5), int(i * mx / 5):int((i + 1) * mx / 5)].mean()
    return E[::-1], w, h, hm                        # row 0 = north, like the DEM
def match(E):
    ny, nx = E.shape
    e = E - E.mean(); en = np.sqrt((e ** 2).sum())
    H, W = D.shape
    oh, ow = H - ny + 1, W - nx + 1
    num = np.zeros((oh, ow)); s1 = np.zeros((oh, ow)); s2 = np.zeros((oh, ow))
    for j in range(ny):
        for i in range(nx):
            win = D[j:j + oh, i:i + ow]
            num += e[j, i] * win; s1 += win; s2 += win * win
    n = nx * ny
    var = s2 - s1 * s1 / n
    ncc = num / (en * np.sqrt(np.maximum(var, 1e-6)))
    # vertical offset: export heights should be absolute, so mean difference counts too
    off = np.abs(s1 / n - E.mean())
    return ncc, off
for zp in sys.argv[1:]:
    E, w, h, hm = export_grid(zp)
    ncc, off = match(E)
    score = ncc - off / 20.0
    print(f"{Path(zp).name}: {w:.0f} x {h:.0f} m, relief {E.max() - E.min():.1f} m (heights {E.min():.1f}..{E.max():.1f})")
    order = np.argsort(-score.ravel())
    shown = []
    for k in order:
        r, c = divmod(k, score.shape[1])
        if any(abs(r - a) < 15 and abs(c - b) < 15 for a, b in shown):
            continue
        shown.append((r, c))
        lat_nw = 17 - (r_a + r) * P; lon_w = -23 + (c_a + c) * P
        lat_sw = lat_nw - E.shape[0] * P
        print(f"   ncc {ncc[r, c]:.3f}  height off {off[r, c]:5.1f} m  SW lat {lat_sw:.5f} lon {lon_w:.5f}")
        if len(shown) == 4:
            break
