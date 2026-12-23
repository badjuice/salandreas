#!/usr/bin/env python3
"""Download the OpenStreetMap extracts.

    tools/.venv/bin/python tools/fetch_osm.py            # writes data/osm/espargos.osm
    tools/.venv/bin/python tools/fetch_osm.py --island   # writes data/osm/sal.osm (the whole island)

espargos.osm is the one used for landmarks, POI names, street and district names in the
exported core of the map; convert_maps.py aligns it to the topoexport map by matching building
positions, so the exact box doesn't matter. sal.osm covers the whole island (coastline, roads,
places) for tools/island_base.py; it is fetched in strips (the API's /map call stops at 50 000
nodes) and merged. OSM data is (c) OpenStreetMap contributors, ODbL.
"""
import sys
import time
import urllib.request
import xml.etree.ElementTree as ET
from pathlib import Path

BBOX = (-23.000, 16.700, -22.875, 16.795)   # min lon, min lat, max lon, max lat (Espargos, the ground round it, the whole runway, Pedra de Lume, Palmeira)
ISLAND_BBOX = (-23.02, 16.57, -22.85, 16.87)  # the whole of Sal and the sea round it
ISLAND_STRIPS = 6
DATA = Path(__file__).resolve().parent.parent / "data/osm"


def fetch(bbox):
    url = "https://api.openstreetmap.org/api/0.6/map?bbox=" + ",".join(f"{v:.5f}" for v in bbox)
    req = urllib.request.Request(url, headers={"User-Agent": "map-tools/1.0"})
    with urllib.request.urlopen(req, timeout=180) as r:
        return r.read()


def main():
    DATA.mkdir(parents=True, exist_ok=True)
    if "--island" not in sys.argv:
        out = DATA / "espargos.osm"
        out.write_bytes(fetch(BBOX))
        print(f"wrote {out} ({out.stat().st_size // 1024} KiB)")
        return
    lo_lon, lo_lat, hi_lon, hi_lat = ISLAND_BBOX
    seen = {"node": {}, "way": {}, "relation": {}}
    for i in range(ISLAND_STRIPS):
        a = lo_lat + (hi_lat - lo_lat) * i / ISLAND_STRIPS
        b = lo_lat + (hi_lat - lo_lat) * (i + 1) / ISLAND_STRIPS
        root = ET.fromstring(fetch((lo_lon, a, hi_lon, b)))
        n = 0
        for el in root:
            if el.tag in seen and el.get("id") not in seen[el.tag]:
                seen[el.tag][el.get("id")] = el
                n += 1
        print(f"strip {i + 1}/{ISLAND_STRIPS} (lat {a:.3f}..{b:.3f}): {n} new elements", flush=True)
        time.sleep(2.0)
    root = ET.Element("osm", version="0.6", generator="tools/fetch_osm.py (merged strips)",
                      copyright="OpenStreetMap and contributors", license="http://opendatacommons.org/licenses/odbl/1-0/")
    ET.SubElement(root, "bounds", minlat=str(lo_lat), minlon=str(lo_lon), maxlat=str(hi_lat), maxlon=str(hi_lon))
    for kind in ("node", "way", "relation"):
        for el in seen[kind].values():
            root.append(el)
    out = DATA / "sal.osm"
    ET.ElementTree(root).write(out, encoding="UTF-8", xml_declaration=True)
    print(f"wrote {out} ({out.stat().st_size // 1024} KiB): "
          + ", ".join(f"{len(v)} {k}s" for k, v in seen.items()))


if __name__ == "__main__":
    main()
