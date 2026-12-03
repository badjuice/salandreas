# Changelog

All notable changes to Salandreas are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses
[Semantic Versioning](https://semver.org/) (0.x while it is a prototype).

The version lives in `project.godot` (`application/config/version`) and shows on the
debug line in game (F1).

## [Unreleased]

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
