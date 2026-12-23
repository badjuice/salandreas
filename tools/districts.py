"""Neighbourhoods, fictional street names and official small place names (post-processing step).

Reads what convert_maps.py wrote to data/espargos and adds:
  - districts.png: L8 index mask on the heightmap grid (0 = none, i+1 = district i)
  - districts.json: {"districts": [{name, real, centroid, area, border}], "spots": [{name, kind, pos, radius}]}
  - roads.json: a "name" on every road (real OSM names kept; fictional ones are flagged
    "name_fictional" so a rerun replaces only those)

Districts are GTA-like: about the same size, and their borders run along roads wherever
there is one. The land minus the road ribbons is flood-filled into blocks; whole blocks are
grouped by an area-balanced k-means (a power diagram whose weights grow for districts that
are too big), so borders only cross a block where the block itself is bigger than a district
(open desert, the mountain). Names are official only (OpenStreetMap place points inside the
district); built-up districts without one take their town's name, the rest is "Badlands", and
neighbours with the same name merge. Small places (squares, pitches) keep OSM names only.

  tools/.venv/bin/python tools/districts.py [--debug out.png]
"""
import argparse
import json
import math
import random
from collections import deque
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

DATA = Path(__file__).resolve().parent.parent / "data" / "espargos"
SEED = 7
TARGET_AREA = 95_000.0          # m² per district (the town is about 1 km²)
SPLIT_BLOCK = 0.45              # blocks bigger than this × target are cut into pieces
PIECE = 0.25                    # ... of about this × target, so the balancing has room
TOWN_REACH = 150.0              # m from a building that counts as built-up...
EMPTY_WEIGHT = 0.15             # ...beyond it the land counts this much towards a district's size
                                # (open desert gets districts about 7x bigger than the town's)
LAND_MIN = 0.4                  # height above sea level that counts as land
SPLIT_CLASSES = ("major", "minor", "unknown")

FORCED = {"Morro Curral": "volcano"}     # name -> place type that must own its own district
BADLANDS = "Badlands"            # land no official source names yet
TOWN_MIN_BUILDINGS = 15          # a district with this many buildings is part of the town...
TOWN_NAME_REACH = 2500.0         # ...nearest within this distance (m), and takes its name

# fictional street names, Cape Verdean flavour
STREET_WORDS = [
    "da Morabeza", "das Salinas", "do Vento", "dos Pescadores", "da Bruma", "do Sal", "da Morna",
    "da Coladeira", "do Funaná", "das Acácias", "do Pilão", "da Cachupa", "do Grogue", "da Lua",
    "do Farol", "das Dunas", "do Areal", "das Gaivotas", "do Atum", "da Garoupa", "das Conchas",
    "do Batuque", "da Tabanka", "do Aluguer", "dos Marinheiros", "da Esperança", "da Saudade",
    "do Sol Nascente", "da Brisa", "das Cabras", "do Poço", "da Calheta", "do Lajedo",
    "dos Coqueiros", "da Ribeira Seca", "do Pico", "das Palmeiras", "do Monte Grande",
    "da Boa Vista", "dos Emigrantes", "da Amizade", "do Cavaquinho", "da Rabeca", "do Xerém",
    "do Cuscus", "da Lagosta", "do Polvo", "da Moreia", "das Tartarugas", "do Coral",
    "do Harmatão", "da Chuva Rara", "do Sossego", "da Liberdade", "do Trabalho", "da Juventude",
    "das Mulheres", "do Pescador Velho", "do Burro", "da Fonte", "dos Ventos Alísios",
    "do Pôr do Sol", "da Areia Branca", "do Salineiro", "do Mar Azul", "da Ilha", "da Travessia",
]
# streets passing a landmark take its name (GTA-ish: "Rua do Estádio")
LANDMARK_WORDS = {"stadium": "do Estádio", "hospital": "da Clínica", "police": "da Esquadra",
                  "church": "da Igreja", "school": "da Escola", "fire_station": "dos Bombeiros",
                  "market": "do Mercado", "tower": "das Antenas", "tank": "do Reservatório"}


def log(*a):
    print("[districts]", *a, flush=True)


def load():
    meta = json.loads((DATA / "meta.json").read_text())
    rows, cols = meta["rows"], meta["cols"]
    hm = np.fromfile(DATA / "heightmap.bin", dtype=np.float32).reshape(rows, cols)
    roads = json.loads((DATA / "roads.json").read_text())
    lm = json.loads((DATA / "landmarks.json").read_text())
    blds = json.loads((DATA / "buildings.json").read_text())
    coast = json.loads((DATA / "coast.json").read_text())
    isl = json.loads((DATA / "islands.json").read_text())
    return meta, hm, roads, lm, blds, coast, isl


def to_px(meta, x, z):
    ox, oz = meta["origin"]
    return ((x - ox) / meta["step"], (z - oz) / meta["step"])


def to_world(meta, c, r):
    ox, oz = meta["origin"]
    return (ox + c * meta["step"], oz + r * meta["step"])


def label_components(mask):
    """4-connected components of a bool grid. Returns (labels int32, count)."""
    rows, cols = mask.shape
    lab = np.zeros(mask.shape, np.int32)
    n = 0
    m = mask.copy()
    for r0, c0 in zip(*np.nonzero(mask)):
        if not m[r0, c0]:
            continue
        n += 1
        q = deque([(r0, c0)])
        m[r0, c0] = False
        while q:
            r, c = q.popleft()
            lab[r, c] = n
            for rr, cc in ((r + 1, c), (r - 1, c), (r, c + 1), (r, c - 1)):
                if 0 <= rr < rows and 0 <= cc < cols and m[rr, cc]:
                    m[rr, cc] = False
                    q.append((rr, cc))
    return lab, n


def fill_from_neighbours(lab, land):
    """Spread labels into unlabelled land cells (the road ribbons) one ring at a time."""
    lab = lab.copy()
    for _ in range(200):
        hole = land & (lab == 0)
        if not hole.any():
            break
        grown = lab.copy()
        for dr, dc in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            sh = np.roll(lab, (dr, dc), (0, 1))
            take = hole & (grown == 0) & (sh > 0)
            grown[take] = sh[take]
        lab = grown
    return lab


def nearest_centroid(pts, cent, budget=2_000_000):
    """Index of the nearest centroid for each point, in batches so memory stays small
    (the desert alone is millions of cells against hundreds of pieces)."""
    out = np.empty(len(pts), np.int32)
    n = max(1, budget // max(1, len(cent)))
    for s in range(0, len(pts), n):
        d = ((pts[s:s + n, None, :] - cent[None, :, :]) ** 2).sum(-1)
        out[s:s + n] = d.argmin(1)
    return out


def kmeans_cells(pts, k, rng, iters=25):
    cent = pts[rng.choice(len(pts), k, replace=False)].astype(float)
    for _ in range(iters):
        a = nearest_centroid(pts, cent)
        for i in range(k):
            if (a == i).any():
                cent[i] = pts[a == i].mean(0)
    return a


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--debug", default="")
    args = ap.parse_args()
    rng = np.random.default_rng(SEED)
    meta, hm, roads, lm, blds, coast, isl = load()
    rows, cols, step = meta["rows"], meta["cols"], meta["step"]
    cell = step * step
    sea = coast.get("sea_level", 0.0)

    # --- land: the main landmass only (islets keep their own names) ----------------------
    land_all = hm > sea + LAND_MIN
    # since v0.25: land is what the open sea doesn't reach (the Pedra de Lume crater floor and
    # the salt pans lie below the sea but are land)
    base = meta.get("base")
    if base and (DATA / "ocean_mask.png").exists():
        ocean = np.array(Image.open(DATA / "ocean_mask.png")) > 127
        bo, bs = base["origin"], base["step"]
        xs = meta["origin"][0] + np.arange(cols) * step
        zs = meta["origin"][1] + np.arange(rows) * step
        bc = np.clip(np.round((xs - bo[0]) / bs).astype(int), 0, base["cols"] - 1)
        br = np.clip(np.round((zs - bo[1]) / bs).astype(int), 0, base["rows"] - 1)
        land_all = ~ocean[br[:, None], bc[None, :]] & (hm > -15.0)
    comp, n = label_components(land_all)
    sizes = np.bincount(comp.ravel())
    sizes[0] = 0
    land = comp == sizes.argmax()
    log(f"land {land.sum() * cell / 1e6:.2f} km², {n} landmasses")
    # how much each cell counts towards a district's size: built-up ground in full, open
    # desert far less (between the town and Pedra de Lume, say)
    img = Image.new("L", (cols, rows), 0)
    dr = ImageDraw.Draw(img)
    rad = TOWN_REACH / step
    for bd in blds:
        fp = np.array(bd["footprint"], float)
        if len(fp) == 0:
            continue
        cx, cy = to_px(meta, fp[:, 0].mean(), fp[:, 1].mean())
        dr.ellipse([cx - rad, cy - rad, cx + rad, cy + rad], fill=255)
    W = np.where(np.array(img) > 0, 1.0, EMPTY_WEIGHT)
    land_area = (W * land).sum() * cell
    log(f"weighted land {land_area / 1e6:.2f} km² (built-up {(land & (W == 1.0)).sum() * cell / 1e6:.2f} km²)")

    # --- roads cut the land into blocks ------------------------------------------------
    img = Image.new("L", (cols, rows), 0)
    dr = ImageDraw.Draw(img)
    for rd in roads:
        if rd["class"] not in SPLIT_CLASSES:
            continue
        pts = [to_px(meta, p[0], p[2]) for p in rd["points"]]
        w = max(2, int(round((rd["width"] + 1.0) / step)))
        dr.line(pts, fill=255, width=w)
        for p in pts:
            dr.ellipse([p[0] - w / 2, p[1] - w / 2, p[0] + w / 2, p[1] + w / 2], fill=255)
    road_px = np.array(img) > 0
    # the beach seaward of the ring road joins whatever district is inland of it
    beach = np.array(Image.open(DATA / "coast_mask.png")) > 127
    blocks, nb = label_components(land & ~road_px & ~beach)
    log(f"{nb} blocks")

    # tiny slivers (traffic islands) join the surrounding road and get filled later
    bsz = np.bincount(blocks.ravel(), minlength=nb + 1) * cell
    tiny = bsz < 150.0
    bsz = np.bincount(blocks.ravel(), weights=W.ravel(), minlength=nb + 1) * cell
    tiny[0] = False
    blocks[tiny[blocks]] = 0

    # big blocks (desert, mountain) are cut into district-sized pieces
    k_total = max(4, int(round(land_area / TARGET_AREA)))
    target = land_area / k_total
    next_id = blocks.max() + 1
    for b in np.unique(blocks):
        if b == 0 or bsz[b] <= SPLIT_BLOCK * target:
            continue
        rr, cc = np.nonzero(blocks == b)
        pieces = int(math.ceil(bsz[b] / (PIECE * target)))
        if pieces < 2:
            continue
        pts = np.stack([cc, rr], 1)
        sub = pts[:: max(1, len(pts) // 6000)]
        a_sub = kmeans_cells(sub.astype(float), pieces, rng)
        cent = np.array([sub[a_sub == i].mean(0) for i in range(pieces)])
        a = nearest_centroid(pts.astype(np.float32), cent.astype(np.float32))
        for i in range(1, pieces):
            blocks[rr[a == i], cc[a == i]] = next_id
            next_id += 1

    ids = [b for b in np.unique(blocks) if b != 0]
    rr, cc = np.nonzero(blocks)
    bl = blocks[rr, cc]
    order = np.argsort(bl)
    bl, rr, cc = bl[order], rr[order], cc[order]
    starts = np.searchsorted(bl, ids)
    ends = np.searchsorted(bl, ids, side="right")
    b_area = np.array([W[rr[s:e], cc[s:e]].sum() * cell for s, e in zip(starts, ends)])
    b_cent = np.array([[cc[s:e].mean(), rr[s:e].mean()] for s, e in zip(starts, ends)]) * step
    log(f"{len(ids)} blocks after splitting, K = {k_total}, target {target:.0f} m²")

    # --- block adjacency: blocks touching across a road -----------------------------------
    full = fill_from_neighbours(blocks, land)
    # weigh each block with the road and beach it will be given at the end (fill_from_neighbours
    # below), or districts on a long beach end up far bigger than the balancing thought
    fa = np.bincount(full.ravel(), weights=W.ravel(), minlength=int(blocks.max()) + 1) * cell
    b_area = np.array([max(fa[b], ba) for b, ba in zip(ids, b_area)])
    idx = {b: i for i, b in enumerate(ids)}
    nbrs = [set() for _ in ids]
    for sh in ((0, 1), (1, 0)):
        a_ = full[: rows - sh[0], : cols - sh[1]]
        b_ = full[sh[0]:, sh[1]:]
        m = (a_ != b_) & (a_ > 0) & (b_ > 0)
        for u, v in set(zip(a_[m].tolist(), b_[m].tolist())):
            if u in idx and v in idx:
                nbrs[idx[u]].add(idx[v])
                nbrs[idx[v]].add(idx[u])

    def connected(members):
        members = set(members)
        if not members:
            return True
        start = next(iter(members))
        seen_, q = {start}, [start]
        while q:
            u = q.pop()
            for v in nbrs[u]:
                if v in members and v not in seen_:
                    seen_.add(v)
                    q.append(v)
        return len(seen_) == len(members)

    # --- start: area-weighted k-means on blocks, then grow by the graph -------------------
    best = None
    for attempt in range(36):
        pick = [rng.choice(len(ids), p=b_area / b_area.sum())]
        while len(pick) < k_total:     # k-means++ seeding, area weighted
            d = ((b_cent[:, None, :] - b_cent[pick][None]) ** 2).sum(-1).min(1) * b_area
            pick.append(rng.choice(len(ids), p=d / d.sum()))
        cent = b_cent[pick].astype(float)
        for it in range(30):
            a = ((b_cent[:, None, :] - cent[None]) ** 2).sum(-1).argmin(1)
            for i in range(k_total):
                if (a == i).any():
                    cent[i] = (b_cent[a == i] * b_area[a == i, None]).sum(0) / b_area[a == i].sum()
        a = balance(a, k_total, b_area, b_cent, nbrs, connected, target)
        area = np.bincount(a, weights=b_area, minlength=k_total)
        spread = np.abs(area / area.mean() - 1.0).max()      # as even as possible among themselves
        if best is None or spread < best[0]:
            best = (spread, a.copy())
    a = best[1]
    log(f"block grouping: worst size off by {best[0] * 100:.0f} %")

    dmask = np.zeros((rows, cols), np.int32)
    for i, (s_, e_) in enumerate(zip(starts, ends)):
        dmask[rr[s_:e_], cc[s_:e_]] = a[i] + 1
    dmask = fill_from_neighbours(dmask, land)

    # --- the airport is a district of its own (the aerodrome fence line from OSM) -----------
    airport_name, ap_file = None, DATA / "airport.json"
    if ap_file.exists():
        ap = json.loads(ap_file.read_text())
        if len(ap.get("aerodrome", [])) >= 3:
            img = Image.new("L", (cols, rows), 0)
            ImageDraw.Draw(img).polygon([to_px(meta, x, z) for x, z in ap["aerodrome"]], fill=255)
            in_ap = (np.array(img) > 0) & land
            if in_ap.sum() * cell > 0.25 * target:
                dmask[in_ap] = k_total + 1
                k_total += 1
                airport_name = ap.get("name") or "Aeroporto"
                # districts the airport swallowed (or left as slivers) give their cells to a neighbour
                for d in range(1, k_total):
                    m = dmask == d
                    if 0 < m.sum() * cell < 0.25 * target:
                        dmask[m] = 0
                dmask = fill_from_neighbours(dmask, land)
                used_ids = [d for d in range(1, k_total + 1) if (dmask == d).any()]
                remap = np.zeros(k_total + 1, np.int32)
                for new_i, d in enumerate(used_ids):
                    remap[d] = new_i + 1
                dmask = remap[dmask]
                k_total = len(used_ids)
                log(f"airport district: {in_ap.sum() * cell / 1e6:.2f} km² ({airport_name})")

    # --- names --------------------------------------------------------------------------
    areas = np.array([(dmask == d + 1).sum() * cell for d in range(k_total)])
    cents = []
    for d in range(k_total):
        r_, c_ = np.nonzero(dmask == d + 1)
        cents.append(to_world(meta, c_.mean(), r_.mean()) if len(r_) else (0.0, 0.0))
    cents = np.array(cents)
    names = [None] * k_total
    real = [True] * k_total

    def district_at(x, z):
        c, r = to_px(meta, x, z)
        c, r = int(round(c)), int(round(r))
        if 0 <= r < rows and 0 <= c < cols:
            return int(dmask[r, c]) - 1
        return -1

    if airport_name:
        names[k_total - 1] = airport_name      # its id is the last one (remapped in order)
    places = lm.get("places", [])
    for pl in places:
        if FORCED.get(pl["name"]) == pl["type"]:
            d = district_at(*pl["pos"])
            if d >= 0:
                names[d] = pl["name"]
    # Only official names (OpenStreetMap), and only where OSM puts them: a district takes the
    # name of a neighbourhood, settlement, locality or hill whose OSM point lies inside it
    # (settlements and neighbourhoods first). Built-up districts left over take the name of
    # the town or village they belong to; the rest is "Badlands" until an official name turns
    # up. Neighbouring districts with the same name are then merged.
    rank = {"suburb": 0, "neighbourhood": 0, "quarter": 0, "village": 1, "town": 1, "hamlet": 1,
            "locality": 2, "volcano": 3, "peak": 3}
    for pl in sorted(places, key=lambda pl: rank.get(pl["type"], 9)):
        if pl["type"] not in rank or pl["name"] in names or pl["name"] == "Espargos":
            continue
        d = district_at(*pl["pos"])
        if d >= 0 and names[d] is None:
            names[d] = pl["name"]
    settlements = [(pl["name"], tuple(pl["pos"])) for pl in places if pl["type"] in ("town", "village", "hamlet")]
    built = np.zeros(k_total)
    for bd in blds:
        fp = np.array(bd["footprint"], float)
        if len(fp):
            d = district_at(fp[:, 0].mean(), fp[:, 1].mean())
            if d >= 0:
                built[d] += 1
    for d in range(k_total):
        if names[d] is not None:
            continue
        near = min(settlements, key=lambda t: math.dist(t[1], cents[d]), default=None)
        if built[d] >= TOWN_MIN_BUILDINGS and near and math.dist(near[1], cents[d]) < TOWN_NAME_REACH:
            names[d] = near[0]
        else:
            names[d] = BADLANDS
            real[d] = False

    # merge neighbouring districts that share a name
    adj = set()
    for sh in ((0, 1), (1, 0)):
        a_ = dmask[: rows - sh[0], : cols - sh[1]]
        b_ = dmask[sh[0]:, sh[1]:]
        m = (a_ != b_) & (a_ > 0) & (b_ > 0)
        adj |= set(zip(a_[m].tolist(), b_[m].tolist()))
    parent = list(range(k_total + 1))

    def root(x):
        while parent[x] != x:
            parent[x] = parent[parent[x]]
            x = parent[x]
        return x
    for u, v in adj:
        if names[u - 1] == names[v - 1]:
            parent[root(u)] = root(v)
    groups = sorted(set(root(d) for d in range(1, k_total + 1)))
    remap = np.zeros(k_total + 1, np.int32)
    for new_i, g in enumerate(groups):
        for d in range(1, k_total + 1):
            if root(d) == g:
                remap[d] = new_i + 1
    old_names, old_real = names, real
    names = [None] * len(groups)
    real = [True] * len(groups)
    for d in range(1, k_total + 1):
        names[remap[d] - 1] = old_names[d - 1]
        real[remap[d] - 1] = old_real[d - 1]
    dmask = remap[dmask]
    k_total = len(groups)
    areas = np.array([(dmask == d + 1).sum() * cell for d in range(k_total)])
    cents = []
    for d in range(k_total):
        r_, c_ = np.nonzero(dmask == d + 1)
        cents.append(to_world(meta, c_.mean(), r_.mean()) if len(r_) else (0.0, 0.0))
    cents = np.array(cents)
    log(f"{k_total} districts after merging same-named neighbours; "
        f"{sum(1 for n in names if n == BADLANDS)} Badlands pieces, "
        f"{sum(areas[d] for d in range(k_total) if names[d] == BADLANDS) / 1e6:.1f} km²")

    # --- borders, for the big map -------------------------------------------------------
    borders = []
    for d in range(k_total):
        m = dmask == d + 1
        edge = m & ~(np.roll(m, 1, 0) & np.roll(m, -1, 0) & np.roll(m, 1, 1) & np.roll(m, -1, 1))
        borders.append(int(edge.sum()))

    # --- street names -------------------------------------------------------------------
    street_names(roads, blds, lm, rng)

    # --- small places -------------------------------------------------------------------
    spots = []
    for ar in lm.get("areas", []):
        poly = np.array(ar["polygon"])
        c = poly.mean(0)
        rad = float(np.sqrt(((poly - c) ** 2).sum(1)).max()) + 4.0
        nm = ar.get("name")      # official (OSM) names only
        if nm:
            spots.append({"name": nm, "kind": ar["kind"], "pos": [round(float(c[0]), 2), round(float(c[1]), 2)],
                          "radius": round(min(rad, 60.0), 1)})
    beach = coast.get("palms", [])
    if not coast.get("port") is None and coast["port"]:
        pass

    # --- write --------------------------------------------------------------------------
    Image.fromarray(dmask.astype(np.uint8), "L").save(DATA / "districts.png")
    out = {"districts": [], "spots": spots}
    for d in range(k_total):
        out["districts"].append({"name": names[d], "real": real[d],
                                 "centroid": [round(float(cents[d][0]), 1), round(float(cents[d][1]), 1)],
                                 "area": round(float(areas[d]))})
    (DATA / "districts.json").write_text(json.dumps(out, ensure_ascii=False, indent=1))
    (DATA / "roads.json").write_text(json.dumps(roads, ensure_ascii=False))
    for d in np.argsort(-areas):
        log(f"  {names[d]:<22} {areas[d] / 1e3:6.0f}k m²  ({areas[d] / target * 100:4.0f} %)  centre {cents[d][0]:.0f}, {cents[d][1]:.0f}")
    log(f"{len(spots)} named spots, {sum(1 for r in roads if r.get('name'))}/{len(roads)} roads named")

    if args.debug:
        debug_png(args.debug, meta, dmask, roads, names, cents, k_total)


def balance(a, k, area_b, cent_b, nbrs, connected, target):
    """Move boundary blocks between neighbouring districts until sizes are as even as they
    get, keeping every district in one piece and reasonably round."""
    a = a.copy()
    # one piece each first: detached bits join the neighbour they touch most
    for d in range(k):
        members = [i for i in range(len(a)) if a[i] == d]
        while members and not connected(members):
            # keep the biggest component
            comps, left = [], set(members)
            while left:
                st = left.pop()
                comp, q = {st}, [st]
                while q:
                    u = q.pop()
                    for v in nbrs[u]:
                        if v in left:
                            left.discard(v)
                            comp.add(v)
                            q.append(v)
                comps.append(comp)
            comps.sort(key=lambda c: -sum(area_b[i] for i in c))
            for comp in comps[1:]:
                votes = {}
                for u in comp:
                    for v in nbrs[u]:
                        if a[v] != d:
                            votes[a[v]] = votes.get(a[v], 0) + 1
                if votes:
                    for u in comp:
                        a[u] = max(votes, key=votes.get)
            members = [i for i in range(len(a)) if a[i] == d]
            break
    for _ in range(12000):
        area = np.bincount(a, weights=area_b, minlength=k)
        cent = np.array([(cent_b[a == d] * area_b[a == d, None]).sum(0) / max(area[d], 1.0) for d in range(k)])
        best, best_gain = None, 1e-4
        for u in range(len(a)):
            da = a[u]
            for v in nbrs[u]:
                db = a[v]
                if db == da or area[da] <= area[db]:
                    continue
                x = area_b[u] / target
                pa, pb = area[da] / target, area[db] / target
                gain = (pa - 1) ** 2 + (pb - 1) ** 2 - (pa - x - 1) ** 2 - (pb + x - 1) ** 2
                # roundness: prefer handing over blocks that sit closer to the receiver
                gain -= 0.02 * (np.linalg.norm(cent_b[u] - cent[db]) - np.linalg.norm(cent_b[u] - cent[da])) / 100.0
                if gain > best_gain:
                    best, best_gain = (u, db), gain
        if best is None:
            break
        u, db = best
        old = a[u]
        rest = [i for i in range(len(a)) if a[i] == old and i != u]
        if not rest or not connected(rest):
            # can't take this one without splitting the donor: mark by a tiny nudge and retry
            nbrs_u = nbrs[u]
            nbrs[u] = set(x for x in nbrs_u if a[x] == old)
            continue
        a[u] = db
    return a


def street_names(roads, blds, lm, rng):
    """Chain unnamed road axes into streets (straight on through junctions) and name them."""
    for r in roads:
        if r.get("name_fictional"):
            r.pop("name", None)
            r.pop("name_fictional", None)

    def ends(r):
        p = r["points"]
        a, b = np.array([p[0][0], p[0][2]]), np.array([p[-1][0], p[-1][2]])
        da = np.array([p[1][0] - p[0][0], p[1][2] - p[0][2]])
        db = np.array([p[-2][0] - p[-1][0], p[-2][2] - p[-1][2]])
        return [(a, da / (np.linalg.norm(da) + 1e-9)), (b, db / (np.linalg.norm(db) + 1e-9))]

    def length(r):
        p = np.array([[q[0], q[2]] for q in r["points"]])
        return float(np.linalg.norm(np.diff(p, axis=0), axis=1).sum())

    E = [ends(r) for r in roads]
    unnamed = [i for i, r in enumerate(roads) if not r.get("name")]
    free = set(unnamed)
    chains = []
    for i in sorted(unnamed, key=lambda i: -length(roads[i])):
        if i not in free:
            continue
        free.discard(i)
        chain = [i]
        for side in (0, 1):
            cur, cur_end = i, side
            while True:
                p, d = E[cur][cur_end]
                best, best_dot, best_end = None, 0.8, None   # within ~37° of straight on
                for j in free:
                    if roads[j]["class"] == "path" and roads[i]["class"] != "path":
                        continue
                    for je in (0, 1):
                        q, dq = E[j][je]
                        if np.linalg.norm(q - p) < 4.0:
                            dot = float(-np.dot(d, dq))    # leaving cur in -d, entering j along -dq
                            if dot > best_dot:
                                best, best_dot, best_end = j, dot, je
                if best is None:
                    break
                free.discard(best)
                chain.append(best)
                cur, cur_end = best, 1 - best_end
        chains.append(chain)

    marks = []
    for b in blds:
        k = b.get("feature") or b.get("kind")
        if k in LANDMARK_WORDS and b.get("footprint"):
            poly = np.array(b["footprint"])
            marks.append((LANDMARK_WORDS[k], poly.mean(0)))
    for ar in lm.get("areas", []):
        if ar["kind"] == "stadium":
            marks.append((LANDMARK_WORDS["stadium"], np.array(ar["polygon"]).mean(0)))

    words = list(STREET_WORDS)
    random.Random(SEED).shuffle(words)
    wi = 0
    used = set(r.get("name") for r in roads if r.get("name"))
    for chain in chains:
        total = sum(length(roads[j]) for j in chain)
        cls = max((roads[j]["class"] for j in chain), key=lambda c: ["path", "unknown", "minor", "major"].index(c))
        prefix = {"major": "Avenida", "path": "Caminho"}.get(cls, "Travessa" if total < 90.0 else "Rua")
        pts = np.array([[q[0], q[2]] for j in chain for q in roads[j]["points"]])
        name = None
        for word, c in marks:
            if np.sqrt(((pts - c) ** 2).sum(1)).min() < 45.0 and f"{prefix} {word}" not in used:
                name = f"{prefix} {word}"
                break
        while name is None or name in used:
            name = f"{prefix} {words[wi % len(words)]}" + ("" if wi < len(words) else f" {wi // len(words) + 1}")
            wi += 1
        used.add(name)
        for j in chain:
            roads[j]["name"] = name
            roads[j]["name_fictional"] = True
    log(f"{len(chains)} fictional streets")


def debug_png(path, meta, dmask, roads, names, cents, k):
    rng = random.Random(3)
    pal = np.array([[0, 0, 0]] + [[rng.randint(60, 230) for _ in range(3)] for _ in range(k)], np.uint8)
    img = Image.fromarray(pal[dmask]).convert("RGB")
    dr = ImageDraw.Draw(img)
    for rd in roads:
        pts = [to_px(meta, p[0], p[2]) for p in rd["points"]]
        dr.line(pts, fill=(30, 30, 30) if rd["class"] != "path" else (90, 90, 90), width=2)
    for d in range(k):
        c, r = to_px(meta, *cents[d])
        dr.text((c - 30, r), names[d], fill=(255, 255, 255))
    img = img.resize((img.width * 2, img.height * 2), Image.NEAREST)
    img.save(path)


if __name__ == "__main__":
    main()
