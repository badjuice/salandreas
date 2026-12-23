"""The whole island of Sal at 8 m, for convert_maps.py: the ground outside the exported core.

  - heights: the Copernicus GLO-30 elevation model (30 m, ~/.cache/salandreas/dem/), bicubic,
    with the buildings taken out of it where OSM has buildings (the model is a surface model:
    Santa Maria's hotels stand on it as 10-20 m bumps) and a little fine relief added
  - land and sea: the OpenStreetMap coastline (data/osm/sal.osm, tools/fetch_osm.py --island)
  - the sea bed falls away from the coast to a shelf; the land just inside the coast is kept
    above the water, except inland hollows (the Pedra de Lume crater floor lies below the sea)
  - ocean: the sea connected to the open ocean (the crater and the salt pans are not)

The grid is aligned to the core (the 2 m exported map): the core's rectangle sits on the
BASE_CHUNK lattice, so the base terrain's chunks either lie wholly inside it (not built) or
wholly outside. Everything in Godot XZ (x east, z south), metres; game coordinates come from
OSM local metres through the converter's osm_to_game affine.
"""
import math
import xml.etree.ElementTree as ET
from pathlib import Path

import numpy as np

BASE_STEP = 8.0
BASE_CHUNK = 256.0             # base terrain chunk (m); the core's edges lie on this lattice
SEA_MARGIN = 1500.0            # sea round the island's bounding box (m)
DEM = Path.home() / ".cache/salandreas/dem/Copernicus_DSM_COG_10_N16_00_W023_00_DEM.tif"
DEM_LAT0, DEM_LON0, DEM_RES = 17.0, -23.0, 1.0 / 3600.0   # north-west corner, 1 arc second
URBAN_OPEN = 7                 # DEM pixels: opening window that takes the buildings out (210 m)
URBAN_REACH = 2                # DEM pixels round a building that count as town
SHELF_DEPTH = 22.0             # sea bed depth far from the coast (m)
SHELF_REACH = 700.0            # ...reached this far out (e-folding, m)
SHORE_DEPTH = 0.35             # sea bed at the waterline
SHORE_SLOPE = 0.045            # first metres out: 4.5 % down
LAND_MIN = 0.3                 # land at the coast stands at least this high...
LAND_SLOPE = 0.03              # ...rising at least this much a metre inland...
LAND_LIFT_REACH = 120.0        # ...within this distance of the coast (inland hollows stay low)
DETAIL_AMP = 0.45              # fine relief added to the 30 m model (m)
SEED = 20261223


def osm_local(lat0, lon0):
    """(lat, lon) arrays -> OSM local metres, as tools/osm_landmarks.parse_osm projects."""
    kx = 111320.0 * math.cos(math.radians(lat0))
    ky = 110574.0
    return lambda lat, lon: np.stack([(np.asarray(lon) - lon0) * kx, (np.asarray(lat) - lat0) * ky], -1), kx, ky


class Geo:
    """lat/lon <-> game XZ through OSM local metres and the converter's osm_to_game affine."""

    def __init__(self, osm_to_game, lat0, lon0):
        self.A = np.asarray(osm_to_game, np.float64).reshape(2, 3)
        self.to_local, self.kx, self.ky = osm_local(lat0, lon0)
        self.lat0, self.lon0 = lat0, lon0
        self.Ainv = np.linalg.inv(np.vstack([self.A, [0, 0, 1]]))[:2]

    def game(self, lat, lon):
        p = self.to_local(lat, lon)
        return p @ self.A[:, :2].T + self.A[:, 2]

    def latlon(self, x, z):
        p = np.stack([np.asarray(x, np.float64), np.asarray(z, np.float64)], -1)
        loc = p @ self.Ainv[:, :2].T + self.Ainv[:, 2]
        return loc[..., 1] / self.ky + self.lat0, loc[..., 0] / self.kx + self.lon0


def read_osm(path):
    root = ET.parse(path).getroot()
    nodes = {e.get("id"): (float(e.get("lat")), float(e.get("lon"))) for e in root.iter("node")}
    coast, buildings, ways = [], [], []
    for w in root.iter("way"):
        tags = {t.get("k"): t.get("v") for t in w.findall("tag")}
        pts = [nodes[n.get("ref")] for n in w.findall("nd") if n.get("ref") in nodes]
        if len(pts) < 2:
            continue
        if tags.get("natural") == "coastline":
            coast.append(pts)
        elif "building" in tags:
            buildings.append(np.mean(pts, 0))
        ways.append((tags, pts))
    places = []
    for e in root.iter("node"):
        tags = {t.get("k"): t.get("v") for t in e.findall("tag")}
        if "place" in tags and "name" in tags:
            places.append((tags, (float(e.get("lat")), float(e.get("lon")))))
    return coast, np.array(buildings).reshape(-1, 2), ways, places


def land_polygons(coast_ways):
    """Closed land polygons (lon, lat) from the coastline ways (OSM: land on the left)."""
    from shapely.geometry import LineString
    from shapely.ops import linemerge, polygonize
    merged = linemerge([LineString([(lo, la) for la, lo in w]) for w in coast_ways])
    return sorted(polygonize(merged), key=lambda p: -p.area)


def _filter(a, k, op):
    from numpy.lib.stride_tricks import sliding_window_view
    p = np.pad(a, k // 2, mode="edge")
    return op(sliding_window_view(p, (k, k)), axis=(-2, -1))


def load_dem(lat_lo, lat_hi, lon_lo, lon_hi, building_ll, log):
    """The DEM window (rows from north) with buildings opened out of town areas, and its
    north-west pixel's (lat, lon) index offsets."""
    from PIL import Image
    Image.MAX_IMAGE_PIXELS = None
    im = Image.open(DEM)
    r0 = max(0, int((DEM_LAT0 - lat_hi) / DEM_RES) - 4)
    r1 = int((DEM_LAT0 - lat_lo) / DEM_RES) + 4
    c0 = max(0, int((lon_lo - DEM_LON0) / DEM_RES) - 4)
    c1 = int((lon_hi - DEM_LON0) / DEM_RES) + 4
    dem = np.asarray(im.crop((c0, r0, c1, r1)), np.float32).copy()
    if len(building_ll):
        town = np.zeros(dem.shape, bool)
        br = ((DEM_LAT0 - building_ll[:, 0]) / DEM_RES).astype(int) - r0
        bc = ((building_ll[:, 1] - DEM_LON0) / DEM_RES).astype(int) - c0
        ok = (br >= 0) & (bc >= 0) & (br < dem.shape[0]) & (bc < dem.shape[1])
        town[br[ok], bc[ok]] = True
        town = _filter(town.astype(np.uint8), 2 * URBAN_REACH + 1, np.max).astype(bool)
        opened = _filter(_filter(dem, URBAN_OPEN, np.min), URBAN_OPEN, np.max)
        w = _filter(town.astype(np.float32), 5, np.mean)       # soft edge round the towns
        changed = (dem - opened) * w
        dem = dem - changed
        log(f"island base: buildings taken out of the elevation model over {town.sum() * 0.09:.0f} ha "
            f"of town (up to {changed.max():.1f} m)")
    return dem, r0, c0


def bicubic(img, r, c):
    """Catmull-Rom sample of img at fractional (row, col) arrays."""
    r = np.clip(r, 1, img.shape[0] - 3)
    c = np.clip(c, 1, img.shape[1] - 3)
    ri, ci = np.floor(r).astype(int), np.floor(c).astype(int)
    fr, fc = r - ri, c - ci

    def w(t):
        t2, t3 = t * t, t * t * t
        return [-0.5 * t3 + t2 - 0.5 * t, 1.5 * t3 - 2.5 * t2 + 1, -1.5 * t3 + 2 * t2 + 0.5 * t, 0.5 * t3 - 0.5 * t2]
    wr, wc = w(fr), w(fc)
    out = np.zeros(r.shape, np.float64)
    for i in range(4):
        row = np.zeros(r.shape, np.float64)
        for j in range(4):
            row += wc[j] * img[ri + i - 1, ci + j - 1]
        out += wr[i] * row
    return out


def coast_distance(land, step, limit):
    """Distance (m) to the other side of the coast for every cell (land: to the sea, sea: to the
    land), exact enough for profiles: a chamfer sweep done on a coarse grid for the far field and
    on the grid itself near the coast."""
    import coast as _coast
    near_l = _coast.grid_distance(~land, step, 240.0)
    near_s = _coast.grid_distance(land, step, 240.0)
    k = 4
    rows, cols = land.shape
    cr, cc = -(-rows // k), -(-cols // k)
    pad = np.zeros((cr * k, cc * k), bool)
    pad[:rows, :cols] = land
    coarse = pad.reshape(cr, k, cc, k).mean((1, 3)) > 0.5
    far_l = _coast.grid_distance(~coarse, step * k, limit)
    far_s = _coast.grid_distance(coarse, step * k, limit)
    far_l = np.repeat(np.repeat(far_l, k, 0), k, 1)[:rows, :cols]
    far_s = np.repeat(np.repeat(far_s, k, 0), k, 1)[:rows, :cols]
    d_land = np.where(np.isfinite(near_l), near_l, np.maximum(far_l, 240.0))
    d_sea = np.where(np.isfinite(near_s), near_s, np.maximum(far_s, 240.0))
    d_land[~np.isfinite(d_land)] = limit
    d_sea[~np.isfinite(d_sea)] = limit
    return np.where(land, d_land, 0.0), np.where(land, 0.0, d_sea)


def build(osm_path, geo, core_rect, log):
    """core_rect: (x0, z0, x1, z1) of the core heightmap in game XZ. Returns a dict: heights
    (rows, cols float32), origin, step, land (bool), ocean (bool), land polygons in game XZ,
    places [(tags, (x, z))]."""
    coast_ways, building_ll, ways, places = read_osm(osm_path)
    polys = land_polygons(coast_ways)
    if not polys:
        raise RuntimeError(f"no closed coastline in {osm_path}")
    game_polys = []
    for p in polys:
        lon, lat = np.asarray(p.exterior.coords).T
        game_polys.append(geo.game(lat, lon))
    allp = np.vstack(game_polys)
    lo = allp.min(0) - SEA_MARGIN
    hi = allp.max(0) + SEA_MARGIN
    cx0, cz0, cx1, cz1 = core_rect
    lo = np.minimum(lo, [cx0 - BASE_CHUNK, cz0 - BASE_CHUNK])
    hi = np.maximum(hi, [cx1 + BASE_CHUNK, cz1 + BASE_CHUNK])
    # the lattice through the core's corner
    ox = cx0 - math.ceil((cx0 - lo[0]) / BASE_CHUNK) * BASE_CHUNK
    oz = cz0 - math.ceil((cz0 - lo[1]) / BASE_CHUNK) * BASE_CHUNK
    nx = math.ceil((hi[0] - ox) / BASE_CHUNK)
    nz = math.ceil((hi[1] - oz) / BASE_CHUNK)
    per = int(BASE_CHUNK / BASE_STEP)
    cols, rows = nx * per + 1, nz * per + 1
    log(f"island base: {cols} x {rows} at {BASE_STEP:.0f} m ({(cols - 1) * BASE_STEP / 1000:.1f} x "
        f"{(rows - 1) * BASE_STEP / 1000:.1f} km), land {sum(p.area for p in polys) * geo.kx * geo.ky / 1e6:.1f} km² "
        f"in {len(polys)} pieces")
    xs = ox + np.arange(cols) * BASE_STEP
    zs = oz + np.arange(rows) * BASE_STEP

    # --- land mask: the coastline polygons rasterised on the grid
    from PIL import Image, ImageDraw
    img = Image.new("L", (cols, rows), 0)
    dr = ImageDraw.Draw(img)
    for gp, p in zip(game_polys, polys):
        dr.polygon([((x - ox) / BASE_STEP, (z - oz) / BASE_STEP) for x, z in gp], fill=255)
        for hole in p.interiors:
            hlon, hlat = np.asarray(hole.coords).T
            hg = geo.game(hlat, hlon)
            dr.polygon([((x - ox) / BASE_STEP, (z - oz) / BASE_STEP) for x, z in hg], fill=0)
    land = np.asarray(img) > 127

    # --- heights from the elevation model, row by row band (memory)
    lat_c, lon_c = geo.latlon(np.array([xs[0], xs[-1], xs[0], xs[-1]]), np.array([zs[0], zs[0], zs[-1], zs[-1]]))
    dem, r0, c0 = load_dem(lat_c.min(), lat_c.max(), lon_c.min(), lon_c.max(), building_ll, log)
    hm = np.zeros((rows, cols), np.float32)
    X = xs[None, :]
    for a in range(0, rows, 512):
        b = min(rows, a + 512)
        Z = zs[a:b, None]
        lat, lon = geo.latlon(np.broadcast_to(X, (b - a, cols)), np.broadcast_to(Z, (b - a, cols)))
        rr = (DEM_LAT0 - lat) / DEM_RES - 0.5 - r0
        cc = (lon - DEM_LON0) / DEM_RES - 0.5 - c0
        hm[a:b] = bicubic(dem, rr, cc)

    # --- fine relief the 30 m model can't hold
    import coast as _coast
    rng = np.random.default_rng(SEED)
    detail = np.zeros_like(hm)
    for cell_m, w in ((64.0, 0.6), (32.0, 0.3), (16.0, 0.15)):
        detail += w * _coast.value_noise(hm.shape, max(2, int(cell_m / BASE_STEP)), rng).astype(np.float32)
    detail *= DETAIL_AMP / 1.05

    # --- coast: sea bed out to the shelf, land kept above the water near the coast
    d_land, d_sea = coast_distance(land, BASE_STEP, 6000.0)
    sea_bed = -(SHORE_DEPTH + np.minimum(SHORE_SLOPE * d_sea, 3.0)
                + (SHELF_DEPTH - 3.0) * (1.0 - np.exp(-d_sea / SHELF_REACH)))
    sea_bed += detail * 1.5 * np.clip(d_sea / 200.0, 0, 1)
    lifted = np.maximum(hm, LAND_MIN + LAND_SLOPE * d_land)
    lift_w = np.clip(1.0 - (d_land - LAND_LIFT_REACH * 0.5) / (LAND_LIFT_REACH * 0.5), 0, 1)
    hm_land = hm + (lifted - hm) * lift_w + detail * np.clip(d_land / 40.0, 0, 1)
    hm = np.where(land, hm_land, sea_bed).astype(np.float32)
    ocean = ~land
    low_inland = land & (hm < 0.0)
    log(f"island base: heights {hm.min():.1f}..{hm.max():.1f} m, {low_inland.sum() * BASE_STEP ** 2 / 1e6:.2f} km² "
        f"of land below the sea (the crater floor)")
    gplaces = []
    for tags, (la, lo_) in places:
        g = geo.game(np.array([la]), np.array([lo_]))[0]
        gplaces.append((tags, (float(g[0]), float(g[1]))))
    return {"heights": hm, "origin": (float(ox), float(oz)), "step": BASE_STEP, "cols": cols, "rows": rows,
            "land": land, "ocean": ocean, "polygons": game_polys, "places": gplaces, "ways": ways, "geo": geo}


def sample(base, x, z):
    """Bilinear base height at game XZ arrays (same diagonal-free bilinear: smooth enough at 8 m)."""
    hm = base["heights"]
    ox, oz = base["origin"]
    s = base["step"]
    c = np.clip((np.asarray(x) - ox) / s, 0, base["cols"] - 1.001)
    r = np.clip((np.asarray(z) - oz) / s, 0, base["rows"] - 1.001)
    c0, r0 = np.floor(c).astype(int), np.floor(r).astype(int)
    fc, fr = c - c0, r - r0
    return (hm[r0, c0] * (1 - fc) * (1 - fr) + hm[r0, c0 + 1] * fc * (1 - fr)
            + hm[r0 + 1, c0] * (1 - fc) * fr + hm[r0 + 1, c0 + 1] * fc * fr)


def write(base, out, log):
    from PIL import Image, ImageFilter
    import coast as _coast
    out = Path(out)
    hm = base["heights"]
    (out / "base_height.bin").write_bytes(hm.astype("<f4").tobytes())
    Image.fromarray((base["ocean"] * 255).astype(np.uint8), "L").save(out / "ocean_mask.png")
    # beach sand and sea bed for the terrain shader, as coast_mask.png on the core
    d_land = _coast.grid_distance(~base["land"], base["step"], 96.0)
    sand = base["land"] & (d_land < 90.0)
    m = np.where(base["land"], sand * np.clip(1.0 - d_land / 90.0, 0, 1) * np.clip((1.6 - hm) / 0.8, 0, 1), 1.0)
    Image.fromarray((np.clip(m, 0, 1) * 255).astype(np.uint8), "L").filter(ImageFilter.GaussianBlur(0.8)).save(
        out / "base_coast_mask.png")
    log("island base: wrote base_height.bin, ocean_mask.png, base_coast_mask.png")


ROAD_KINDS = {"motorway": 3, "trunk": 3, "primary": 3, "secondary": 2, "tertiary": 2, "unclassified": 1,
              "residential": 1, "service": 1, "living_street": 1, "track": 0, "path": 0}


def write_overview(base, path, core_roads, islands, log):
    """The whole island as one picture (one pixel per base sample, north up as the game's -z):
    hillshade, sea by depth, OSM roads; for the big map and the minimap off the core."""
    from PIL import Image, ImageDraw
    hm = base["heights"]
    gz_, gx_ = np.gradient(hm, base["step"])
    shade = np.clip(0.72 + (-gx_ * 0.6 - gz_ * 0.8) * 1.2, 0.35, 1.15)
    hn = np.clip(hm / 120.0, 0, 1)
    land_rgb = np.stack([(214 - 40 * hn) * shade, (196 - 50 * hn) * shade, (150 - 50 * hn) * shade], -1)
    depth = np.clip(-hm / 22.0, 0, 1)
    sea_rgb = np.stack([90 - 60 * depth, 170 - 80 * depth, 190 - 40 * depth], -1)
    rgb = np.where(base["land"][..., None] | (hm > 0)[..., None], land_rgb, sea_rgb)
    img = Image.fromarray(np.clip(rgb, 0, 255).astype(np.uint8), "RGB")
    dr = ImageDraw.Draw(img)
    ox, oz = base["origin"]
    s = base["step"]
    geo = base["geo"]
    for tags, pts in base["ways"]:
        k = ROAD_KINDS.get(tags.get("highway"))
        if k is None:
            continue
        ll = np.array(pts)
        g = geo.game(ll[:, 0], ll[:, 1])
        col = [(150, 120, 80), (245, 245, 240), (250, 230, 150), (250, 200, 110)][k]
        dr.line([((x - ox) / s, (z - oz) / s) for x, z in g], fill=col, width=1 if k < 2 else 2)
    img.save(path)
    log(f"island base: wrote {Path(path).name} ({img.size[0]}x{img.size[1]})")


ISLAND_ROAD = {   # highway -> (class, width m, paved)
    "motorway": ("major", 9.0, True), "trunk": ("major", 9.0, True), "primary": ("major", 8.5, True),
    "secondary": ("major", 7.5, True), "tertiary": ("minor", 7.0, True), "unclassified": ("minor", 6.0, True),
    "residential": ("minor", 6.0, True), "living_street": ("minor", 5.0, True), "service": ("minor", 4.5, True),
    "track": ("track", 4.0, False), "path": ("path", 1.8, False), "bridleway": ("path", 1.8, False),
}
UNPAVED = {"unpaved", "dirt", "gravel", "ground", "sand", "compacted", "fine_gravel", "earth", "rock", "pebblestone"}


def island_roads(base, frames, core_roads, h_world, log):
    """The OSM roads of the whole island that the core doesn't already have: outside every
    export's frame and more than 8 m from any core road. Points every ~4 m with heights from
    h_world(x, z) arrays."""
    from PIL import Image, ImageDraw
    from shapely.geometry import LineString
    ox, oz = base["origin"]
    cell = 4.0
    W = int((base["cols"] - 1) * base["step"] / cell) + 1
    H = int((base["rows"] - 1) * base["step"] / cell) + 1
    img = Image.new("1", (W, H), 0)
    dr = ImageDraw.Draw(img)
    for r in core_roads:
        pts = [((q[0] - ox) / cell, (q[2] - oz) / cell) for q in r["points"]]
        if len(pts) >= 2:
            dr.line(pts, fill=1, width=int(2 * (r["width"] / 2 + 8.0) / cell))
    taken = np.asarray(img)
    fr = np.array(frames, float).reshape(-1, 4)
    geo = base["geo"]
    out = []
    total = 0.0
    for tags, ll in base["ways"]:
        kind = ISLAND_ROAD.get(tags.get("highway"))
        if kind is None or tags.get("area") == "yes":
            continue
        cls, width, paved = kind
        if tags.get("surface") in UNPAVED:
            paved = False
        a = np.array(ll)
        g = geo.game(a[:, 0], a[:, 1])
        line = LineString(g)
        n = max(2, int(line.length / 4.0) + 1)
        pts = np.array([line.interpolate(t, normalized=True).coords[0] for t in np.linspace(0, 1, n)])
        inside = np.zeros(len(pts), bool)
        for x0, z0, x1, z1 in fr:
            inside |= (pts[:, 0] >= x0) & (pts[:, 0] <= x1) & (pts[:, 1] >= z0) & (pts[:, 1] <= z1)
        ci = np.clip(((pts[:, 0] - ox) / cell).astype(int), 0, W - 1)
        ri = np.clip(((pts[:, 1] - oz) / cell).astype(int), 0, H - 1)
        keep = ~inside & ~taken[ri, ci]
        run = []
        for p, k in list(zip(pts, keep)) + [(None, False)]:
            if k:
                run.append(p)
                continue
            if len(run) >= 3:
                rp = np.array(run)
                length = float(np.linalg.norm(np.diff(rp, axis=0), axis=1).sum())
                if length > 20.0:
                    y = h_world(rp[:, 0], rp[:, 1])
                    out.append({"class": cls, "width": width, "paved": paved, "name": tags.get("name", ""),
                                "ref": tags.get("ref", ""),
                                "points": [[round(float(x), 2), round(float(yy), 3), round(float(z), 2)]
                                           for (x, z), yy in zip(rp, y)]})
                    total += length
            run = []
    log(f"island roads: {len(out)} pieces, {total / 1000:.1f} km off the core's own roads")
    return out
