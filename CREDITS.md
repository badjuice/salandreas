# Credits and licences

## Map data
- Map data © OpenStreetMap contributors, available under the Open Database License (ODbL).
  https://www.openstreetmap.org/copyright (exported via cadmapper.com, and `data/osm/espargos.osm`
  downloaded from the OSM API for landmarks, names and points of interest)
- Buildings, roads, trees, green areas and waterways: Overture Maps Foundation, 2026 (ODbL).
- Terrain: OpenGeoHub Ensemble Digital Terrain Model (EDTM) 2023, CC BY 4.0. Ho, Y.-F., Hengl, T.,
  Parente, L. (2023). https://doi.org/10.5281/zenodo.7676373
- Tree canopy: Meta and World Resources Institute, Global Canopy Height Maps v2, CC BY 4.0.
- Exported via topoexport.com.
- Building sections: Google Open Buildings v3 (`data/openbuildings/espargos.csv`), used under ODbL v1.0
  (the dataset is offered under CC BY 4.0 or ODbL at the user's choice). W. Sirko et al.,
  "Continental-Scale Building Detection from High Resolution Satellite Imagery", 2021.
  https://sites.research.google/open-buildings/

The files in `data/osm/`, `data/openbuildings/` and `data/espargos/` are, or are derived from, the data above, so the ODbL share-alike terms
apply to them.

## Assets
- Prototype textures: Kenney (www.kenney.nl), CC0 1.0. See `assets/textures/prototype/License.txt`.
- Character and animations: Universal Animation Library (standard / free edition) by Quaternius,
  CC0 1.0. https://quaternius.itch.io/universal-animation-library
  (glTF copy from github.com/J-Ponzo/gltf-universal-animation-library). See `assets/characters/ual/LICENSE.txt`.
- Skybox: "Kloofendal 48d Partly Cloudy (Pure Sky)" by Greg Zaal and Jarod Guest, Poly Haven,
  CC0 1.0. https://polyhaven.com/a/kloofendal_48d_partly_cloudy_puresky
- Ground photo textures (`assets/textures/polyhaven/`): "Dry Ground Rocks", "Asphalt 02",
  "Asphalt 04" and "Concrete Floor 02" (the apron slabs are cut from it), Poly Haven, CC0 1.0.
  https://polyhaven.com/textures
- Weapon icons (`assets/ui/icons/*.png`): cut out of icon sheets the project owner made with
  Google Gemini (`tools/icons.py`; see WEAPONS-TODO.md for which sheet tile is which). The
  nightstick, molotov, bottle and stone icons (`*.svg`) are drawn for the project in the same style.
- HUD font: Pricedown by Typodermic Fonts (Ray Larabie), https://typodermicfonts.com/pricedown/.
  **Not included in this repository.** The free Typodermic Desktop EULA (v260817) forbids sharing
  the font file and embedding it in games or software, so each developer drops their own copy
  (`Pricedown Bl.otf` as downloaded, or `pricedown.otf`/`.ttf`) into `assets/fonts/`, which git
  ignores. Shipping a build with it needs a game/app licence from Typodermic. Without it the HUD
  falls back to a heavy system font.
- Vehicle-name font: Bank Gothic (demo copy, `BankGothic.otf`), and area-name font: Chapter
  Twelve by Måns Grebäck, https://www.mansgreback.com/product/chapter-twelve (personal use only;
  `ChapterTwelve.otf`). **Neither is included in this repository**; drop your own copies into
  `assets/fonts/` (git ignores it). Without them those lines fall back to the HUD font. A
  released build needs proper licences for both.
