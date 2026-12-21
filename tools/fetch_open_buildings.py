#!/usr/bin/env python3
"""Download Google Open Buildings footprints (v3) for Espargos.

    tools/.venv/bin/python tools/fetch_open_buildings.py   # writes data/openbuildings/espargos.csv

Open Buildings is a satellite-imagery building footprint dataset by Google Research, much more
detailed than OpenStreetMap here (single roofs instead of whole blocks). convert_maps.py uses it
to split large footprints into separate buildings (tools/sections.py).
Licence: CC BY 4.0 or ODbL v1.0, at the user's option. https://sites.research.google/open-buildings/
"""
import csv
import gzip
import io
import urllib.request
from pathlib import Path

BBOX = (-23.000, 16.700, -22.875, 16.795)   # min lon, min lat, max lon, max lat (same as OSM): Espargos, the ground round it, the whole runway, Pedra de Lume, Palmeira
TILE = "https://storage.googleapis.com/open-buildings-data/v3/polygons_s2_level_4_gzip/095_buildings.csv.gz"
OUT = Path(__file__).resolve().parent.parent / "data/openbuildings/espargos.csv"

req = urllib.request.Request(TILE, headers={"User-Agent": "map-tools/1.0"})
with urllib.request.urlopen(req, timeout=600) as r:
    data = gzip.decompress(r.read())
csv.field_size_limit(10 ** 9)
rows = csv.reader(io.StringIO(data.decode()))
header = next(rows)
OUT.parent.mkdir(parents=True, exist_ok=True)
n = 0
with OUT.open("w", newline="") as f:
    w = csv.writer(f)
    w.writerow(["confidence", "geometry"])
    for row in rows:
        lat, lon = float(row[0]), float(row[1])
        if BBOX[1] <= lat <= BBOX[3] and BBOX[0] <= lon <= BBOX[2]:
            w.writerow([row[3], row[4]])
            n += 1
print(f"wrote {OUT}: {n} footprints")
