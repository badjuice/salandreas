# The "Sal in Salandreas" page

Builds the coverage-history page (a claude.ai artifact: `index.html` + `data.json` + `basemap/*.jpg`).

- `fetch_tiles.py OUT_DIR`: OpenStreetMap tiles for the basemap (the island at zoom 14, the band
  around Espargos at zoom 15), fetched slowly (4 a second) as the OSM tile policy asks.
- `mosaic.py DIR`: stitches them into `basemap/sal_z14.jpg` and `basemap/espargos_band_z15.jpg`
  and points `DIR/data.json` at them.
- `scan_new.py DATA_DIR ID LABEL DATE NOTE`: adds the map in `DATA_DIR` (normally
  `data/espargos`) as a new scan: fidelity overlay, stats, map edge, export frames, islets.
  Run it in a folder holding `old_data.json` (the page's current data.json),
  `georef_affine.json` (v0.18 game x, z -> lat, lon; fitted on v0.18's map corners) and
  `v0.18.0/buildings.json` (`git show v0.18.0:data/espargos/buildings.json`); scans are placed
  by matching their buildings to v0.18's. Writes `data_new.json`.
- `index.html`: the page (one screen: map with its key, tabs for scans, numbers, next exports).
- `build_standalone.py SITE_DIR LEAFLET_DIR OUT.html`: the page as one self-contained file
  (`SalInSal.html`: Leaflet 1.9.4, the data and the basemaps inlined, about 3 MB) that opens
  offline, on a phone too. SITE_DIR holds the published files, LEAFLET_DIR `leaflet.js` and
  `leaflet.css` (cdnjs, 1.9.4).
