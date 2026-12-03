# Salandreas

Open-world prototype set in Espargos, Sal (Cape Verde), built with Godot 4.7.
Version and history: see [CHANGELOG.md](CHANGELOG.md).

## Play

Open the folder in Godot (`godot project.godot`, or *Import* in the project manager) and press **F5**.

| Key | Action |
|---|---|
| WASD / arrows | Move (relative to the camera) |
| Mouse | Look around |
| Shift (hold) | Sprint |
| Alt (hold) | Walk |
| Space | Jump (hold for a full jump, tap for a hop) |
| Esc | Free / recapture the mouse |
| F1 | Hide / show help and debug line |

`E` (interact) and `F` (vehicle_enter) are already in the input map for later.

## How the world is made

The map is built from real map exports in two steps. Only rerun them when the map data or the
builders change; the results are saved in the project.

1. **Convert** (Python) reads `~/Desktop/sal-maps/*.zip` and writes `data/espargos/`:
   heightmap, building footprints with heights, road centrelines with width/class/sidewalk flag,
   tree positions, green areas, plus `debug_layout.png` to eyeball the result.
   ```
   python3 -m venv tools/.venv && tools/.venv/bin/pip install -r tools/requirements.txt   # once
   tools/.venv/bin/python tools/convert_maps.py
   ```
   Road classes (major/minor/path) come from the cadmapper export, aligned to the topoexport
   data by matching building positions.
   **Landmarks** come from OpenStreetMap (`data/osm/espargos.osm`, refreshed with
   `tools/.venv/bin/python tools/fetch_osm.py`), aligned the same way (`tools/osm_landmarks.py`):
   shop/church/school names on facades, the real police station (Comanda Regional Polícia) and
   clinic (Clínica Sanida, shown as the hospital), the Estádio Marcelo Leitão, sports pitches,
   plazas, pools, monuments, the radio mast on Monte Curral, street and district names. OSM has
   no fire station inside the map, so the converter picks a mid-sized building on a major road
   near the centre and makes it the *Bombeiros*. Sidewalks go on major roads and on roads with enough
   buildings along them, and are dropped where buildings leave no room. Thresholds are at the
   top of `convert_maps.py`.
   **Building sections** (`tools/sections.py`): the map export and OSM often draw a whole block
   or compound as one footprint (the police compound was a single 4700 m² box). Footprints over
   350 m² are cut into the real separate buildings from Google Open Buildings (satellite
   footprints, `data/openbuildings/espargos.csv`, refreshed with
   `tools/.venv/bin/python tools/fetch_open_buildings.py`); blocks it doesn't split are cut
   across their long side. Sections get varied heights. A church, police station, school... gives
   its look to the whole block, but the tower, signs and feature go on the biggest section.
   **Monte Curral** (`tools/mountain.py`, after the coast): rugged volcanic relief with broken
   bands of rock cliffs (too steep to walk up) and scree ledges, away from the roads, the trail
   and the buildings on top, so the road to the mast stays the easy way up. It writes
   `rock_mask.png`, which the terrain shader uses for basalt, scoria and gravel colours.
   **Coast** (`tools/coast.py`): the square map becomes an island town. A ring road, the
   *Avenida Marginal*, runs on a wobbly loop about 40 m inside the original edge (it bends out
   around the radio mast and the stadium). Seaward of it the terrain drops to the sea: wide sand
   beaches with palms where the road is low (north, east, south), a rugged rocky slope below Monte
   Curral (west). The heightmap is grown by 120 m on every side for the sea bed. A small fishing
   port sits at the lowest point of the middle of the east coast. Buildings, roads, trees and
   areas cut by the new coast are removed, roads that cross the ring road are cut to meet it, and
   zig-zag footpaths are smoothed. Constants are at the top of `coast.py`.

2. **Bake** (Godot) builds meshes, collision and materials and saves `scenes/world/espargos.scn`:
   ```
   godot --headless --import                              # once, or after adding assets
   godot --headless --script res://tools/bake_world.gd
   ```
   Materials are written to `assets/materials/*.tres`. You can tweak them in the editor, but a
   re-bake overwrites them.

| Piece | Code |
|---|---|
| Map loading + height/road/building queries | `scripts/world/map_data.gd` |
| Terrain mesh chunks + HeightMapShape3D | `scripts/world/terrain_builder.gd`, `shaders/terrain.gdshader` |
| Roads, sidewalks, curbs | `scripts/world/road_builder.gd` |
| Buildings | `scripts/world/building_builder.gd` |
| Trees + wild vegetation | `scripts/world/vegetation_builder.gd`, `scripts/world/instanced_chunk.gd` |
| Landmarks, signs, stadium, pitches, minimap blips | `scripts/world/landmark_builder.gd` |
| Sea (wavy water, invisible wall a few metres into the water) | `scripts/world/sea_builder.gd`, `shaders/sea.gdshader` |
| Fishing port: quay, jetties, boats, boat yard, breakwaters | `scripts/world/port_builder.gd`, `scripts/world/boat_bob.gd` |
| Street / district names for the HUD | `scripts/world/location_info.gd`, `scripts/ui/location_hud.gd` |
| Minimap geometry (render layer 20) | `scripts/world/minimap_geometry.gd` |

## Player, camera, minimap

- `scripts/player/player.gd`: movement, jumping, animation state machine (built in code from the
  Quaternius animation library), `WeaponHolder` on the right hand. Speeds and jump feel are
  exported, so you can tune them in the inspector on `scenes/player/player.tscn`.
  `input_enabled` / `use_device_input` let vehicles, cutscenes or AI take over later.
- `scripts/player/camera_rig.gd`: SpringArm orbit camera, with a wider field of view when sprinting.
- `scripts/ui/minimap.gd`: an orthographic camera in a SubViewport renders only layer 20.
  The map turns with the camera, like in GTA. Police, hospital, fire station and stadium show
  as blips, pinned to the rim when they're out of range.
- Bottom-right: street and district name when they change (GTA-style).

The character asset also has `Pistol_*`, `Punch_*` and `Driving` animations for later.

## Tests

```
godot --headless --script res://tests/test_player.gd      # movement/jump/curb checks, exit code 0 = pass
godot --headless --script res://tests/test_coast.gd       # beaches, jetties, quay edge, place names
godot --headless --script res://tests/test_mountain.gd    # Monte Curral can't be walked straight up from most sides
godot --script res://tests/capture.gd -- /some/dir        # screenshots from several viewpoints
godot --script res://tests/capture_landmarks.gd -- /some/dir   # screenshots of the landmarks
godot --script res://tests/bench.gd                       # frame-time cost per feature
```
On Wayland, add `--display-driver x11` to the last two. Wayland throttles windows that aren't
in focus to 1 fps.

## Sky

`assets/sky/` holds a CC0 HDRI from Poly Haven, drawn by `shaders/sky_panorama.gdshader`
(the brightness is set by `energy` on the WorldEnvironment's sky material). Below the horizon it
fades to sand; the sea plane covers it out to the horizon. The `Sun` light in `scenes/main.tscn` points
from the sun in that image (48° up), so shadows match the sky. To use another HDRI, find its
brightest pixel (u, v) and aim the light at the direction
`(sin φ sin θ, cos θ, −cos φ sin θ)` with φ = (u − 0.5)·2π and θ = v·π.

## Performance notes

The project uses the **Mobile** renderer, which is fastest on integrated GPUs. It runs at about
40 fps at 1600×900 on an Intel UHD 630. On a dedicated GPU you can switch to Forward+ in
*Project Settings → Rendering → Renderer* and turn SSAO back on in `scenes/main.tscn`.
The terrain doesn't cast shadows; that was the single biggest saving.
