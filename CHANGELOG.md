# Changelog

All notable changes to Salandreas are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses
[Semantic Versioning](https://semver.org/) (0.x while it is a prototype).

The version lives in `project.godot` (`application/config/version`) and shows on the
debug line in game (F1).

## [Unreleased]

## [0.3.0] - 2026-12-03

### Added
- Coastline (`tools/coast.py`): the map is now an island town with an irregular, smooth coast.
  Sand beaches with wet sand at the waterline and palm trees on the low north, east and south
  sides; a rugged rocky slope down to a narrow shore below Monte Curral on the west.
- Ring road *Avenida Marginal* around the whole town (with sidewalks), at most 9% steep. It
  bends out around the radio mast, the stadium and the featured buildings.
- Sea with waves (`shaders/sea.gdshader`): moving surface, ripples, foam at the waterline, and
  turquoise shallows that fade to deep blue. Colour and transparency come from the real water
  depth.
- Fishing port on the east coast: quay with bollards and lamps, two wooden jetties with
  railings, 14 colourful fishing boats bobbing in the water, rock breakwaters, and a boat yard
  with a shed (*Porto de Pesca* / *Estaleiro* signs), a slipway, boats on cradles, crates and
  barrels.
- Port blip (anchor) on the minimap. The minimap now draws sea, beaches, the quay and the
  jetties.
- "Porto de Pesca" district name near the port; the ring road shows as *Avenida Marginal*.
- Invisible wall a few metres into the water, so the player can walk down to the sea but not
  into deep water. At the port it runs along the quay edge, with openings for the jetties.
- `tests/test_coast.gd`: beaches, jetties, quay edge and place names.

### Removed
- 192 buildings cut by the old square edge or standing where the coast and ring road now are,
  plus 6 on ground that had to be reshaped (456 buildings left).
- The winding mountain road on the west edge (it ran off the map). Road stubs left outside the
  ring road, and trees and landmark areas that ended up in the sea.

### Changed
- The heightmap is 120 m larger on every side (585×582 samples) to hold the sea bed.
- Roads that crossed the old map edge now end at the ring road.
- Footpaths (such as the trail over Monte Curral) are smoothed: hairpin zig-zags removed and
  corners rounded.
- Steep slopes look rockier.
- No wild shrubs or grass on beaches, in the sea or on the port quay.

### Fixed
- Square, cut-off map edges with buildings sliced in half at the border.

## [0.2.0] - 2026-12-03

### Added
- Landmarks from OpenStreetMap (`data/osm/espargos.osm`, `tools/fetch_osm.py`,
  `tools/osm_landmarks.py`), aligned to the map by matching building positions.
- Police station (the real Comanda Regional Polícia), hospital (Clínica Sanida) and fire station
  (Bombeiros), with colour bands, big signs, doors, flag, roof cross and hose tower.
- Minimap blips for police, hospital, fire station and stadium, pinned to the rim when far away.
- Estádio Marcelo Leitão (pitch, goals, perimeter wall, floodlights, name over the gate),
  sports pitches with lines and goals or a net, plazas, hotel pools, an obelisk and a statue.
- Radio mast on Monte Curral, bell towers on churches.
- About 30 name signs on shops, churches, schools and public buildings.
- Street and district names in the bottom-right corner (GTA-style), from OSM.
- Photographic skybox (CC0 HDRI from Poly Haven) with the sun light aimed at the sun in the image.
- `tests/capture_landmarks.gd` and `tests/capture_tour.gd` screenshot scripts.
- This changelog and a version number.

### Changed
- Minimap colours landmark buildings, pitches, plazas and pools.
- Sun direction now matches the skybox (from the north-east, 48° up).

### Fixed
- Monuments placed by OSM on a junction or inside a block are moved to the nearest open spot.
- Fire station sign sits above the garage doors on sloping streets.

## [0.1.0] - 2026-12-03

### Added
- Godot 4.7 project (Mobile renderer, Jolt physics).
- World built from the topoexport and cadmapper exports of Espargos: terrain with textures,
  655 buildings, 347 roads with sidewalks on major and busy streets, 482 mapped trees and wild
  vegetation away from houses.
- Third-person player (Quaternius CC0 mannequin): walk, jog, sprint, jump, step up curbs.
- Orbit camera with wall avoidance, GTA-style rotating round minimap.
- Headless movement test (`tests/test_player.gd`), screenshot and benchmark scripts.
