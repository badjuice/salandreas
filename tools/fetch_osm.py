#!/usr/bin/env python3
"""Download the OpenStreetMap extract used for landmarks, POI names, street and district names.

    tools/.venv/bin/python tools/fetch_osm.py      # writes data/osm/espargos.osm

The bounding box is a bit larger than the playable map; convert_maps.py aligns the OSM data
to the topoexport map by matching building positions, so the exact box doesn't matter.
OSM data is (c) OpenStreetMap contributors, ODbL.
"""
import urllib.request
from pathlib import Path

BBOX = (-23.000, 16.700, -22.875, 16.795)   # min lon, min lat, max lon, max lat (Espargos, the ground round it, the whole runway, Pedra de Lume, Palmeira)
OUT = Path(__file__).resolve().parent.parent / "data/osm/espargos.osm"

url = "https://api.openstreetmap.org/api/0.6/map?bbox=" + ",".join(map(str, BBOX))
req = urllib.request.Request(url, headers={"User-Agent": "map-tools/1.0"})
OUT.parent.mkdir(parents=True, exist_ok=True)
with urllib.request.urlopen(req, timeout=120) as r:
    OUT.write_bytes(r.read())
print(f"wrote {OUT} ({OUT.stat().st_size // 1024} KiB)")
