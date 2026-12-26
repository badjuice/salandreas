# Salandreas: development notes

Full controls, HUD details, how the world is built, and notes on every system. The short version is in the [README](../README.md).

## Play

Open the folder in Godot (`godot project.godot`, or *Import* in the project manager) and press **F5**.

| Key | Action |
|---|---|
| WASD / arrows | Move (relative to the camera) |
| Mouse | Look around |
| Shift (hold) | Sprint (on foot and swimming; uses breath) |
| Shift, Shift (double tap, hold) | Sprint even faster, using breath three times as fast |
| Alt (hold) | Walk |
| Space | Jump (hold for a full jump, tap for a hop). At a low wall: speed vault, hands on top (thin walls) or climb onto it (thick ones). Steps up to 36 cm are just walked up |
| C / Ctrl | Crouch (toggle). While running: slide (feet first, carries the speed) |
| Q | Roll |
| Jump at a wall | Under 2.5 m: climb straight up. Up to about 3.5 m: grab the ledge and hang; A/D shimmy, W or Space climb up, S or C let go, S+Space kick off |
| Walk into a ladder | Climb it (W/S), Space jumps off |
| In deep water | Swim (riding the waves; a wake behind you on the surface, breath bubbles under it). C dives: the camera steers, Space rises, C sinks, 30 s of air (then health drains). At a quay or a boat: Space jumps up and grabs the edge |
| Fall towards deep water | High dive, head first. A fall of about 6 m onto anything else: ragdoll, then get up |
| Right mouse (hold) | With fists: fighting stance (face the camera, strafe). With a gun or throwable: aim over the right shoulder (closer camera, crosshair, walk only) |
| Left mouse (gun) | Fire at the crosshair. Without RMB: from the hip (wider spread). SMG, assault rifle and LMG fire while held |
| Left mouse (throwable) | Hold to wind up, let go to throw (longer hold, farther throw). While aiming or winding up, a dotted arc shows the flight and a ring the landing; it turns red when it locks on to a person or car near the aim |
| Shift (aiming) | Swap the camera to the other shoulder |
| Mouse wheel (aiming the sniper) | Zoom in / out (no scope) |
| R | Reload (an empty clip reloads by itself) |
| Mouse wheel | Next / previous weapon carried |
| Middle mouse (hold) | Weapon wheel: time slows, point at a slot (its stats show bottom right), let go to take it |
| Left mouse (fists, no stance) | Light punches: jab, cross, jab... in the direction you face |
| Left mouse (in stance) | Punch. Three in a row: jab, cross, then a hook that knocks people down; pause and it starts over at the jab |
| F (in stance) | Kick |
| Space (in stance) | Dodge |
| F | Get in / out of a vehicle (at speed: jump out); next to an overturned car: push it back over; on a teleport pad: teleport |
| In a vehicle | W accelerate, S brake / reverse, A/D steer, Space handbrake, H horn |
| Esc | Free / recapture the mouse |
| M | Big map (wheel zoom, drag or WASD pan, C centre on player, M/Esc close) |
| Tab | Dev menu: graphics, layers, player tuning, cheats (teleports, noclip), stats |
| F1 | Hide / show the controls (left) and stats (right) |

`E` (interact) is in the input map for later.

### HUD

GTA San Andreas layout in the top-right corner (`scripts/ui/game_hud.gd`): the equipped weapon
(with the ammo under it as total-clip, `68-17`), health and armour bars, the breath bar (O2 with bubbles in the water; on land the lungs, pink,
while sprinting or getting your breath back: run it out and you can only jog until a third is
back), money in Cape Verdean
escudos written the local way (`00017438$00`, the cifrão is the decimal separator; the digits
roll like an odometer and leading zeros are dimmed) and the wanted stars. The weapon slot is
in that weapon's colour (as on the wheel) with a white icon. Everything is 30 % bigger than
SA's own size (`GameHud.BIGGER`), the radar too, and the whole UI scales with the window
(`canvas_items` stretch from 1600 × 900). The stars only show while you're wanted: gold, and
blinking white while the police search or after a change. In a vehicle a
speedometer sits next to the minimap. Text is Pricedown when your own copy is in
`assets/fonts/` (`Pricedown Bl.otf` as Typodermic ships it), else Pixeldown
(`pixeldown.ttf`), else a heavy system font (`scripts/ui/hud_font.gd`). Neither font is in
the repo, see CREDITS.md. Armour absorbs damage first,
except drowning and falls. At zero health: WASTED (the picture drains to grey, the camera
rises and sways), then you wake up outside the hospital without $100. Caught by the police
at one star: BUSTED, the same way, and you're let go outside the police station. The dev menu's Cheats
tab sets money, wanted level, health and armour.

Controls are listed one per line on the left (the driving list in a vehicle); stats one per
line on the right: fps, frame time, CPU % of this process (`/proc/self/stat`), RAM, VRAM,
draw calls, triangles, position, speed, state, neighbourhood.

## How the world is made

The map is built from real map exports in two steps. Only rerun them when the map data or the
builders change; the results are saved in the project.

1. **Convert** (Python) reads the topo exports listed in `DEFAULT_TOPOS` (`~/Desktop/sal-maps/`)
   and writes `data/espargos/`. The export tool stops at about 1 km², so the town comes in
   several exports (eight now: the centre, the west, two side by side north of them, one further
   west, one to the south, the east edge along the Pedra de Lume road and one south-east of the
   centre; together 3.4 x 4.2 km with the sea). The
   first is the reference; each further one is aligned on the buildings it shares with what is
   already merged, its duplicates are dropped and the heightmaps are joined. An export that
   shares no buildings with any merged one (the north pair sits a few metres past the old
   map's edge) is placed by matching both to Google Open Buildings instead
   (`data/openbuildings/espargos.csv`, about 2 m). An export with almost no buildings in open
   desert (the runway's south end: 10 and 4) is placed on a small overlap of its trees when
   20+ of them then line up within a metre, or else found with `tools/locate_export.py` (its
   roads and buildings cross-correlated with the whole island's OSM roads and Open Buildings)
   and given to the converter in `PLACE_HINTS`. Roads an export cut at its edge are joined
   to their continuation in the neighbouring export on a smooth S-curve (or, with none, to
   the road straight ahead as a T-junction); the ground is eased 40 m each side of every seam
   so no step shows. Ground no export covers takes the Copernicus GLO-30 elevation model (see
   *The whole island* below). Heights are metres above the sea (the exports agree with the
   elevation model to 0.1 m), so the game's y = 0 is the real sea level. The converter writes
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
   plazas, pools, monuments, the radio mast on Morro Curral, street and district names. OSM has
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
   **Morro Curral** (`tools/mountain.py`, after the coast): rugged volcanic relief with broken
   bands of rock cliffs (too steep to walk up) and scree ledges, away from the roads, the trail
   and the buildings on top, so the road to the mast stays the easy way up. It writes
   `rock_mask.png`, which the terrain shader uses for basalt, scoria and gravel colours.
   **The whole island** (`tools/island_base.py`, `tools/real_coast.py`): the map is the real
   island of Sal, 30 × 12 km. An 8 m grid covers it all with 1.5 km of sea round it: heights
   from the Copernicus GLO-30 elevation model (`~/.cache/salandreas/dem/`, bicubic, buildings
   opened out of it in the towns, where it is a surface model), land and sea from the
   OpenStreetMap coastline (`data/osm/sal.osm`, `tools/fetch_osm.py --island`), the sea bed
   falling away to a 22 m shelf with `tools/seabed.py`'s relief. The exported core (2 m) sits
   on that grid's 256 m lattice, grown 300 m past the exports' frame; ground no export covers
   takes the elevation model too, eased onto the exports over 60 to 250 m (more where the two
   disagree: the 30 m model rounds off the cliffs the exports keep). The sea is only where the
   open sea reaches: the Pedra de Lume crater floor and the salt pans lie below the sea level
   but are dry (`ocean_mask.png`). Buildings, trees and road stretches in the sea are dropped.
   The island's OSM roads off the core go to `island_roads.json` (plain ribbons in game, no
   sidewalks), its towns and villages to the zone names, and `island_map.png` (hillshade, sea,
   roads) to the big map and the minimap. `CONVERT_CHECKPOINT=<file>` saves the converter's
   state before this step and `CONVERT_RESUME=<file>` starts from it (the merge, buildings and
   OSM before it take most of its 40 minutes).

2. **Bake** (Godot) builds meshes, collision and materials and saves `scenes/world/espargos.scn`:
   ```
   godot --headless --import                              # once, or after adding assets
   godot --headless --script res://tools/bake_world.gd
   ```
   Materials are written to `assets/materials/*.tres`. You can tweak them in the editor, but a
   re-bake overwrites them. The baked scene is not in git (it is ~60 MB): after cloning, run the
   bake once before playing.
   The textures in `assets/textures/grid/` (walls by palette, plinth bands, roofs, asphalt,
   calçada portuguesa in five patterns, cobbles) are generated by `tools/.venv/bin/python tools/make_textures.py`.
   The blockout squares are 50 cm (2 × 2 to the square metre): a wall tile is one 3 m storey of
   6 × 6 squares with a 1 m × 1.25 m window.
   Wall colours: `BuildingBuilder.palette_for` (by height and neighbourhood).

| Piece | Code |
|---|---|
| Map loading + height/road/building queries | `scripts/world/map_data.gd` |
| Terrain mesh chunks + HeightMapShape3D, dry grass patches in the ground shader | `scripts/world/terrain_builder.gd`, `shaders/terrain.gdshader` |
| Roads, sidewalks, curbs | `scripts/world/road_builder.gd` |
| Buildings | `scripts/world/building_builder.gd` |
| Trees + wild vegetation | `scripts/world/vegetation_builder.gd`, `scripts/world/instanced_chunk.gd` |
| Landmarks, signs, stadium, pitches, minimap blips | `scripts/world/landmark_builder.gd` |
| Stadium: running track, grandstand, commentary booth, players' entrance, tunnel, locker rooms | `scripts/world/stadium_builder.gd` |
| Sea (wavy water, two-sided so it shows from below) | `scripts/world/sea_builder.gd`, `shaders/sea.gdshader` |
| Sea bed life: algae, sea grass, rocks, starfish, fish schools | `scripts/world/underwater_builder.gd`, `shaders/fish.gdshader`, `shaders/sway.gdshader` |
| Alley walls, summit road wall, roof ladders | `scripts/world/wall_builder.gd` |
| Antenna farm on Morro Curral | `scripts/world/antenna_builder.gd` |
| Telecom tower on the hill east of town | `scripts/world/comm_tower_builder.gd` |
| Suspension bridge + footbridges | `scripts/world/bridge_builder.gd` |
| Gym, zoo, museum islands | `scripts/world/devspaces/` |
| Fishing port: quay, jetties, boats, boat yard, breakwaters | `scripts/world/port_builder.gd`, `scripts/world/boat_bob.gd` |
| District names for the HUD (street names stay on the map only) | `scripts/world/location_info.gd`, `scripts/ui/location_hud.gd` |
| Minimap geometry (render layer 20) | `scripts/world/minimap_geometry.gd` |

### Town details, islands (converter)

- `tools/town.py`: storeys for every house (mostly one or two, some three to four in the
  centre), recessed top floors, parapets, roof clutter (water tanks, stair huts, rebar of
  unfinished floors); walls that close the gaps narrower than 4.5 m between houses where they
  open onto a street; the wall along the downhill side of the track up Morro Curral.
- `tools/islands.py`: one islet off each tip of the island, about 230 m out: the gym north,
  the zoo south (with Ilhéu da Palmeira, a low sandbank, beside it), the museum east, the
  shooting range west. Irregular coastlines (harmonics plus a headland and a cove each, kept
  away from the bridge landing), flat plateaus and beaches, each on its own 2 m heightmap patch
  (`patch_<kind>.bin`) in the 8 m island grid; plus `islands.json` (outlines, plateaus, bridge
  ends). A suspension bridge each from the shore to the gym, the zoo and the museum; the range
  is reached by the teleport pads.
- `tools/seabed.py`: rolling dunes, rocky ridges and hollows on the open sea's bed (8 m grid,
  so the core and the island meet), faded out towards the beaches; the underwater builder
  scatters big boulders (with collision) on it.
- `tools/districts.py` (runs last): neighbourhoods of about the same size, bordered by roads
  wherever there is one (the land minus the road ribbons is split into blocks, which an
  area-balanced, connectivity-keeping grouping assigns to districts). Names are the real
  neighbourhoods of Espargos from OSM, then other real Sal place names. Unnamed streets get
  fictional Cape Verdean names (streets passing a landmark take its name, e.g. *Rua do
  Estádio*), plazas and pitches get names too. Output: `districts.png/json`, names in
  `roads.json`. It can run on its own after the converter.

## Vehicles

54 parked at fixed spots (`scripts/vehicles/vehicle_spawns.gd`, seeded at bake time; the
museum's scale model has them as pins in the model's colour): eight of each car at the kerb in
town, four quads and four bikes off-road, a few in the stadium car park, by the gym ramps and
out in the desert. A car you jump out of runs down quickly (stalled in gear). The models:

| Vehicle | Like a | Off-road | Steepest climb |
|---|---|---|---|
| Nakato Dynamo | Toyota Dyna flatbed | slow (part-time 4x4) | 35° |
| Nakato Aluguer | Toyota HiAce minibus (the aluguer taxi) | slow (part-time 4x4) | 35° |
| Nakato Hilo | Toyota Hilux double cab | good | 40° |
| Duna Cruiser | Land Cruiser 70 wagon | best car | 40° |
| Brutus Monstro | monster quad | very good | 35° |
| Ventania 450 EXC | KTM 450 EXC enduro | best | 35° |
| Jongola Ferrarghini | Ferrari / Lamborghini supercar, scissor doors (two in town) | hopeless | not measured |

- `scripts/vehicles/vehicle_catalog.gd`: names, sizes, handling numbers, colours.
- `scripts/vehicles/vehicle_model.gd` builds the models; `godot --headless --script
  res://tools/bake_vehicles.gd` writes `scenes/vehicles/*.scn` and `assets/materials/veh_*`.
- `scripts/vehicles/vehicle.gd`: raycast-wheel physics (suspension that stiffens near the end
  of its travel, friction-circle tyres, road vs. sand grip from `LocationInfo.paved()`); each
  wheel feels the ground with rays across the front of its tread (two more ahead at speed), so
  a kerb is ridden up with the lift it takes instead of being hit; the bodies' lower edges are
  chamfered (approach and departure angles), engine death in water, lights, sound
  (`vehicle_sound.gd`, procedural).
- The player's side (walk to the door, open, sit, shut, drive, get out, bail out) is in
  `scripts/player/player.gd`; while seated the player is parented to the vehicle's `Seat`.
  F picks the nearer door: from the passenger side the player sits in and slides across.
- Tyre smoke from wheelspin, skids and locked brakes; sparks where the body scrapes a wall or
  another car. Anyone in front of a moving vehicle is hit (`Vehicle._hit_people`): a shove at
  walking pace, hurt above 4 m/s, knocked down limp above 6.5 m/s.
- Damage (`scripts/vehicles/vehicle_damage.gd`, GTA SA): 1000 health for a car (Dynamo 1500,
  Duna 1250, Aluguer 1100, quad 650, bike 500; `health` in the catalog). Bullets, blasts (7×
  their damage), fire under it and hard crashes or landings (over 7 m/s of sudden change) take
  it down. Below 65 % the engine smokes white, below 40 % black and it loses 30 % of its power,
  below 25 % it is on fire and blows up 6 s later; a car left on its roof for 3.5 s catches
  fire too. The explosion (radius 9 m) hurts and throws everything round it and can set off
  the cars beside it; the wreck is charred black, glassless and dead, burns for 14 s and
  smokes for 45. Whoever drives it is blown out (the player, nearly always WASTED) or killed;
  traffic drivers stop and run as soon as their car catches fire. Wrecks go back to their
  spawn when the player is far away, like moved cars.
- Nothing keeps a car on its wheels (bikes are balanced only while ridden or parked upright):
  a car on its side or roof offers "Press F to flip ... back over" (`Vehicle.is_overturned`,
  `prompt`, `use`; the player's `PUSH` state plays `Push_Loop` while `Vehicle._flip_assist`
  lifts and turns it upright, rolling away from the player).

## Traffic and pedestrians

- `scripts/world/road_graph.gd` (`RoadGraph`, baked into the world scene): every road's centre
  line, width, sidewalk and class, and a spatial hash that finds where roads continue.
- `scripts/traffic/traffic_manager.gd` keeps about 8 cars and 16 walkers around the player:
  spawned out of view 30–150 m away, removed once far behind. Dev menu → Layers → Traffic.
- `scripts/traffic/traffic_driver.gd`: an NPC drives on the right, slows for bends and the
  turn into the next road, stops behind anything in the lane (honks), and after a wait goes
  round it in the other lane. Slow U-turn at dead ends. Stuck for 2.5 s (a curb, a wall, sand):
  backs off with the wheel the other way, then takes the nearest road and carries on. Every
  driver has a pace: one in five dawdles (60-80 % of the road's speed), one in ten speeds
  (120-140 %); trucks and vans are slower.
- `scripts/characters/pedestrian.gd`: the same mannequin in everyday clothes. People walk the
  sidewalks, flee when nudged or hit, go down as a ragdoll when run over or punched hard, and
  get up and run (unless dead). Hit by the player's fists or a melee weapon, a hot-headed
  one (`temper` above 0.4, rolled once) fights back instead (`Mode.FIGHT`: closes in, guard
  up, jabs and crosses that hurt the player) unless the player has a gun out. The crowd in the stadium stand and the people on the quay are
  placed from the baked `PedSpots`.
- Gunfire and explosions make everyone within 45 m run; people standing at a spot head for
  the nearest sidewalk first. Blasts throw them as ragdolls, fire makes them burn and run.
  Anyone killed drops $5-45 in cash, however they died.
- Carjacking: F at an NPC's car (slower than 7 m/s) stops it; the player opens the door,
  punches, pulls the driver out and drives off.

### Police and the wanted level

- `scripts/police/wanted.gd` (`Wanted`, a node of the main scene): crimes add heat, and heat
  turns into stars (50 / 150 / 320 / 600 / 1000 for one to five). Killing someone is a star on
  its own; hurting people, carjacking and shooting near a cop add up; a cop who sees it doubles
  it, and anything done to a cop is far worse. While wanted, 2 / 4 / 6 / 8 cops on foot come
  after you (spawned out of view 35-70 m away). Each star wears off on a timer from the last
  crime, longer the higher the level (20 / 30 / 45 / 60 / 90 s); out of every cop's sight it runs
  twice as fast and the stars blink.
- `scripts/police/police.gd` (`Police`, a `Pedestrian`): Policía Nacional uniform, a nightstick
  or a pistol in the hand. About one in ten people on the streets is a cop on the beat; they
  don't run from gunfire. One star: nightstick out, they run you down; stop or walk next to one
  and you're BUSTED (on foot) — the same grey screen, then you're let go outside the police
  station without your weapons and a fine like the hospital bill; keep running and they club
  you (8 HP). Two stars and up: pistols, they stop 9-22 m away and shoot (6 HP a hit, less in a
  vehicle, worse aim far off or at a moving target). A dead cop drops what was in the hand. They show on the radar
  as dots flashing red and blue.

## Gym, zoo and museum

The islets south of town follow
[Gyms, zoos and museums](https://rystorm.com/blog/gyms-zoos-museums-your-documentation-should-be-in-game):
documentation that lives in the game. All three are generated at bake time from the game itself,
so they stay up to date. Teleport pads link the islands and town: stand on one and press F (the
help box says where it goes); each destination has its colour, and you land on the nearest clear
ground if something is parked on the spot. Ilhéu da Palmeira, the little sandbank with the lawn
chair and the cocktail, has no bridge and no pad. The shooting range has no bridge either: its
pads are the only way there.

- **Gym** (`gym_builder.gd`): a test case for each movement mechanic, measured and colour
  coded from the Player script's numbers (green easy, orange hard, red impossible). It has jump
  gaps, ledge heights, vault walls, slopes, crouch tunnels, ladders, a shimmy wall and depth
  posts in the sea, and vehicle kicker ramps with a quad and a pickup at the run-up. Every case
  leaves a marker, and `tests/test_gym.gd` runs the player through all of them.
- **Zoo** (`zoo_builder.gd`): every vegetation variant, one character per animation clip, every
  material, houses of 1 to 5 storeys, walls, boats, port props and antennas (with the turning
  radar dish), every vehicle model, a swatch of every texture, the lawn chair and cocktail, a pane
  of breakable glass and a ladder. It also has an aquarium (open on top: climb onto its rim, drop in, climb back out) and three lighting booths.
- **Museum** (`museum_builder.gd`): a scale model of the whole map (terrain, every
  building, roads, rippling sea, a rim round the table; 1:60, or smaller once the map outgrows
  the room), plus live exhibits: the
  player's body, a bobbing boat, a fish tank, the alley-wall rule, culling, the wall colours by
  height, a toy minibus on a ring road explaining traffic, and breakable glass.
- **Shooting range** (`range_builder.gd`, Ilhéu da Carreira de Tiro): eight lanes under a red
  canopy with a counter and booth dividers, paper bullseyes at 10, 25, 50 and 75 m with a steel
  popper beside each (a hit knocks it flat and it stands back up after 2 s, `range_popper.gd`),
  an earth berm behind, and a throwing pit with stacks of loose crates for grenades and
  Molotovs. Behind the firing line there is a pickup of every weapon plus health and armour,
  back 3 s after you take it.

Boards carry a short 3D title and a one-line caption; the exhibits do the explaining. The bake
checks that no exhibit pokes into a sign or stands in front of it (`[signs]` lines in the log,
`tests/test_signs.gd`).

## Dev menu (Tab)

`scripts/ui/dev_menu.gd`, built in code and added by `scripts/main.gd`. Use it to find the
best graphics settings for a machine and to see what costs what:

- **Graphics**: lighting and shadows, fog, render and detail distance, render scale and
  upscaler, anti-aliasing, occlusion culling, vsync and fps cap, debug draw modes. Saved to
  `user://dev_menu.cfg` (not loaded in headless runs, so tests see the defaults). *Reset*
  deletes it.
- **Layers**: hide any part of the world and watch the Stats tab.
- **Player**: movement and camera numbers, live (not saved; copy good values into
  `player.gd`).
- **Cheats**: all weapons with ammo, drop all weapons, infinite ammo, teleports to the islets and other places, noclip (WASD, Space up, C down,
  Shift faster), infinite air, time scale.
- **Stats**: fps, frame time, draw calls, triangles, memory. Can stay on screen as an overlay.

## Player, camera, minimap

- `scripts/player/player.gd`: movement, jumping, crouch, running slide, roll, stepping up stairs, speed vault,
  ledge hang and shimmy, climbing up, ladders, swimming, diving and high dives, ragdoll falls
  (a small state machine), and the animation state machine (built in code from the Quaternius
  animation library). The library has no climbing, vault or dive clips, so SkeletonModifier3Ds
  pose on top of it: `arm_reach.gd` (arms up for ledges and ladders; two-bone IK for hands on
  fixed points: handlebars, a wall top, together over the head), `leg_pose.gd` (legs tucked
  over a wall, straight in a dive) and `kick_leg.gd`. `scripts/characters/ragdoll.gd` builds
  the ragdoll at runtime, `character_skin.gd` colours the mannequin per body part. `WeaponHolder` on the right hand. Speeds and jump feel are
  exported, so you can tune them in the inspector on `scenes/player/player.tscn`.
  `input_enabled` / `use_device_input` let vehicles, cutscenes or AI take over later.
- `scripts/player/camera_rig.gd`: SpringArm orbit camera, with a wider field of view when sprinting.
- `scripts/ui/minimap.gd`: an orthographic camera in a SubViewport renders only layer 20,
  coloured like the GTA San Andreas radar (`MinimapGeometry.COLORS`).
  The map turns with the camera, like in GTA. Police, hospital, fire station, stadium, port, gym, zoo and museum show
  as blips, pinned to the rim when they're out of range.
- Bottom-right: street and neighbourhood name in Pricedown when they change (GTA-style; the
  neighbourhood in purple),
  and the vehicle name when getting in.
- `scripts/ui/big_map.gd`: the full-screen map on M. A second orthographic camera over the
  same layer-20 geometry, north-up, with blips, dashed neighbourhood borders and names, plaza
  names close up, and a scale bar. It pauses the game while open.
- Melee: `RMB` stance (legs walk, upper body holds the guard of `Punch_Enter`), `Punch_Jab` /
  `Punch_Cross` in turn, a procedural front kick (`scripts/player/kick_leg.gd`, the library has
  no kick clip) and a dodge roll. Hits shove loose physics bodies and call `take_hit()` on
  anything that has it (for enemies later).

## Weapons

`scripts/weapons/`, GTA San Andreas free aim (hip fire and over the shoulder, no scopes):

- `weapon_catalog.gd`: fists, the pistol (17-round clip), SMG (50, automatic), assault rifle
  (30, automatic), light machine gun (100, automatic, slow to walk with and to reload), sniper
  rifle (5, 110 damage, long range, no scope), the two homemade Boca Bedj, and the throwables:
  grenade, Molotov, bottle and calçada stone. Damage, rate, spread, range, reload time, recoil, walk speed, throw speed
  and mass, ammo in a pickup and the wheel slot.
- `gunplay.gd` (`Gunplay`, a child of the player): the weapon in the right hand (measured
  against the `Pistol_Aim_Neutral` pose), aiming, firing, reloads and throwing. A shot is a
  ray from the camera through the crosshair, then one from the chest to that point, so cover
  in front of the gun stops it. It calls `take_hit(damage, by, "bullet")` (3× in the head),
  pushes rigid bodies and ragdolls, and leaves a bullet-hole decal (also on cars, where it
  moves with them). Effects: muzzle flash and light, a tracer, brass casings that bounce and
  lie for 8 s, recoil on the gun and the camera, dust, sparks off cars, blood off people.
  Throwables wind up while LMB is held and fly along the camera with an upward loft (the spec's
  `loft`: grenades high, stones flat). `throw_plan(power)` gives the launch (with aim assist on
  a person or car within `ASSIST_ANGLE` of the aim: the speed is solved to land on them) and
  `predict()` steps the same gravity and drag to draw the arc and the landing ring.
- `throwable.gd` (`Throwable`): the thrown rigid body. Grenades go off after 3 s; bottles and
  Molotovs shatter on the first thing they touch; stones hurt above 5 m/s and lie for 30 s.
- Boca Bedj ("old mouth" in Kriolu, Cape Verde's homemade guns), pipe, plank, wire, tape and
  rust: the **pistol** (handgun class, 70 damage) and the **shotgun** (its own shotgun class,
  9 pellets of 18). One round a magazine, a slow reload (1.8 / 2.4 s), heavy recoil, a cloud of
  powder smoke with each shot and no casings. Deadly up close only: full damage to 4 / 3 m,
  falling to a tenth by 14 / 12 m (`near` / `far`, `WeaponCatalog.falloff`). Found around town
  and out in the desert, and at the shooting range.
- `explosion.gd`: a shape query over the player, people, ragdolls, cars and props within the
  radius (damage and impulse fall off with distance; vehicles take damage and catch fire), and
  the effect in layers: a white-hot flash, the fireball, its darker rolling body, a column of
  black smoke drifting with the wind, a ring of sand thrown out along the ground, a shockwave
  ring, spark streaks, tumbling debris, a flickering light, a scorch mark; close by the camera
  shakes and the view kicks out (`CameraRig.punch`).
- `fx.gd` (`Fx`): the particle looks shared by fire, smoke and blasts, on the game's own sprite
  sheets in `assets/textures/fx/` (`tools/.venv/bin/python tools/make_fx.py`): four billowing
  puffs, a 16-frame licking-flame flipbook, fiery bursts, a spark streak and the shockwave ring.
  `Fx.placed()` after putting an effect in the world: physics interpolation is on, and a burst
  would otherwise go off where the node was a frame before.
- `fire_patch.gd`: the Molotov's fire, seven beds of flames dropped onto the ground around the
  hit, with black smoke and embers; people in it catch fire (`Pedestrian.ignite`), the player
  takes damage, a car over it catches fire in about 5 s.
- Aiming plays the legs from idle/walk and the arms from `Pistol_Aim_Down/Neutral/Up`, blended
  by the pitch to the crosshair; `Pistol_Reload` and a throwing swing play over it. The camera
  moves over the right shoulder, closer and narrower (`camera_rig.gd`), and
  `scripts/ui/crosshair.gd` draws four arcs that open with the spread (a little with each
  shot) and turn red over a living person. Not aiming, on foot, it's a white dot with a black
  rim in the middle of the screen. Hit markers: an X when a bullet hits someone, an X with a
  dash either side for a headshot, red when it kills (`Gunplay.marker`).
- Weapon classes (GTA SA slots, `WeaponCatalog.CLASSES`): hand, melee, handgun, shotgun, SMG,
  rifle, heavy, sniper, thrown. You carry one weapon of each; walking over a different weapon of a
  class you have shows "Press F to swap the Grenade for the Molotov", and swapping drops yours
  (with what's left in it) behind you. Each weapon has its own colour (`color`), so two of one
  class look different on the HUD and the wheel.
- The nightstick (melee): an overarm swing (`Sword_Attack`), 18 damage, the police's weapon at
  one star.
- `scripts/ui/weapon_wheel.gd`: the middle-mouse weapon wheel, one slot per class clockwise
  from the top, each in the colour of the weapon it holds (empty ones dark, with the class
  name), time at 25 % while it's open. A slim ring: slices 95 px deep at 1080p.
- Juice: heavy guns (recoil 8+) shake the camera a little and kick the field of view; a soft
  tick with each hit marker (a double note for a kill); the screen edges flash red when you're
  hurt and pulse while health is low (`scripts/ui/hurt_flash.gd`).
- `gun_sound.gd`: shots, explosion, glass, throw, fire, dry click, reload, pickup and cash
  sounds, all synthesised (noise crack, falling thump, echo tail), so there are still no audio
  files.
- `weapon_model.gd`: low-poly guns, throwables, heart, body armour, cash and the dashed neon
  ring, merged into one mesh per material. The HUD and wheel icons are white shapes with a black
  outline (`assets/ui/icons/`), cut out of icon sheets by `tools/icons.py`; WEAPONS-TODO.md
  lists the weapons that could come next.
- `strafe_warp.gd`: strafing without strafe clips: in the gun and fighting stances the hips
  and legs turn towards the way the player walks and the spine turns back, so the upper body
  stays on target; walking backwards plays the walk in reverse.
- `pickup.gd` / `pickup_spawns.gd`: Vice City pickups, the item spinning inside neon rings that
  always face the camera (`shaders/pickup_glow.gdshader`: tinted inside, bright enough to
  bloom), coloured by kind: two rings coming and going in turn round weapons, health and
  armour, one steady ring round cash. A pistol, a heart, armour, bottles and stones
  a short walk from the start, 40 more on town sidewalks (55 m apart) and 8 in the barren
  lands, worked out at bake time (`PickupSpawns` in the world scene, 53 in all). They come
  back after 45 s; health and armour stay put when you're full. Dropped cash goes after 60 s.
  WASTED loses every weapon.

The "Sal in Salandreas" page (a private claude.ai artifact: the map of Sal with every scan of
the game's area, coloured by how faithful each part is) is built by `tools/salmap/` (see its
README): OSM basemap tiles, one overlay and the numbers per scan.

## Tests

```
godot --headless --script res://tests/test_player.gd      # movement/jump/curb checks, exit code 0 = pass
godot --headless --script res://tests/test_coast.gd       # beaches, jetties, quay edge, place names
godot --headless --script res://tests/test_mountain.gd    # Morro Curral can't be walked straight up from most sides
godot --headless --script res://tests/test_gym.gd         # runs the player through every gym case + roll, swim, dive
godot --headless --script res://tests/test_signs.gd       # the sign clearance check catches planted clashes
godot --headless --script res://tests/test_districts.gd   # neighbourhoods cover the town, similar sizes, every road named
godot --headless --script res://tests/test_stadium.gd     # walk in through the players' entrance and tunnel; wall out of reach
godot --headless --script res://tests/test_vehicles.gd    # spawns, enter/exit, every model drives, bail out, off-road, drowning
godot --headless --script res://tests/test_traffic.gd     # traffic drives the roads, stops behind you, carjack, run over, passenger door
godot --script res://tests/test_v22.gd                     # double-tap sprint on foot and swimming, one breath for lungs and O2 (bar look, winded), the telecom tower, pitches off the roads, every district named
godot --script res://tests/test_v20.gd                     # wheel slot, Boca Bedj (one round, falloff), car smoke/fire/explosion/chain/crash/molotov, blown out, traffic flees, slide, flip back, fight back, minimap blips, hurt flash
godot --script res://tests/probe_offroad.gd               # vehicle numbers: 0-50/0-80, top speed on road and off it, slope parking; MODE=climb DEGS=30,35,40 for hills
godot --script res://tests/probe_stuck.gd                 # every vehicle slammed into flat and sloping ground (drops, nose-dives, rolls, roof, side): any left in the ground
godot --script res://tests/probe_curb.gd                  # every vehicle at a real sidewalk: straight on, 45° and 25°, gently and flat out; DIST=0.6 nudges up from the kerb, SPEED=40 arrives at 40 km/h, TRACE=<n> prints every n frames, PROFILE=1 the ground across the kerb; sparks show what touched what
godot --script res://tests/capture_tyres.gd -- <dir>      # a car pulling away hard and sliding, from beside the wheels (tyre smoke)
godot --script res://tests/capture_swim.gd -- <dir>       # swimming from the side at the waterline: floating on the swell, the wake, breath bubbles under water
godot --script res://tests/capture_climb.gd -- <dir>      # hanging (front, side, back), shimmying and pulling up onto the zoo aquarium's rim
godot --script res://tests/test_v19.gd                     # hit markers, centre dot, empty car stops, same drop with the wheel open, parked cars, north map
godot --script res://tests/test_v18.gd                     # weapon classes + swap, icons + colours, nightstick, traffic paces, car sizes
godot --script res://tests/test_police.gd                  # stars for crimes, cops come, BUSTED + release at the station, shooting, losing them, cop kill
godot --headless --script res://tests/test_weapons.gd     # clips, semi/auto fire, reloads, wheel, aiming, kills + cash, pickups, grenade, Molotov fire, stone, bottle, WASTED
godot --headless --script res://tests/test_world15.gd     # islets/bridges, teleport pads (F, prompt, clear landing), aquarium in and out, radar, glass, car park
godot --script res://tests/capture_v20.gd -- /some/dir    # wheel, Boca Bedj in hand + models, car smoking/burning/exploding, wreck, grenade, Molotov, hurt flash (ONLY=throw: the throwing arcs)
godot --script res://tests/capture_seam.gd -- /some/dir   # where two map exports meet, from the air (roads carried across, no steps)
godot --script res://tests/capture_v19.gd -- /some/dir    # centre dot, hit markers, white stars, purple location, 50 cm squares, museum model, the north from the air
godot --script res://tests/capture_v18.gd -- /some/dir    # bigger HUD, class wheel, swap prompt, nightstick, seated in each car, cop with nightstick
godot --script res://tests/capture_v17.gd -- /some/dir    # police chasing, aiming and firing, radar dots, BUSTED, release
godot --script res://tests/capture_v16d.gd -- /some/dir   # shooting range (pads, every pickup, poppers, crates), pickup glow blink
godot --script res://tests/capture_v16c.gd -- /some/dir   # stats card with the wheel, peds facing forwards, tracers, blood, one pool + body clean-up, cash, hospital bill, WASTED body
godot --script res://tests/capture_v16b.gd -- /some/dir   # SA HUD, both shoulders, sniper zoom, speedometer; checks Tab only toggles the dev menu
godot --script res://tests/capture_v16.gd -- /some/dir    # pickups + neon rings, aiming, each weapon in hand, weapon wheel, muzzle flash, grenade, Molotov fire, grass patches
godot --script res://tests/capture_v15b.gd -- /some/dir   # wall close-up, calçada patterns, red Dynamo, ocean fish, museum map model
godot --script res://tests/capture_v15.gd -- /some/dir    # streets, palm islet + cocktail, radar cube, ladder, pad prompt, car park, booth glass
godot --script res://tests/capture_v14.gd -- /some/dir    # traffic, people, crowd, carjack, tyre smoke, sparks, run over
godot --script res://tests/capture_v10.gd -- /some/dir    # HUD, stance/punch/kick, diving, big map, WASTED, islets, sea bed
godot --script res://tests/capture_stadium.gd -- /some/dir   # stadium: stand, tunnel, entrance, locker rooms, booth
godot --script res://tests/capture_v11.gd -- /some/dir    # every vehicle and badge, enter sequence, driving, bail, sunk car, museum pins
godot --script res://tests/capture_v07.gd -- /some/dir    # big map, 3D island text
godot --script res://tests/capture_v08.gd -- /some/dir    # museum scale model, island captions
godot --script res://tests/capture_v09.gd -- /some/dir    # fog and render distance, before/after, timed
godot --script res://tests/capture_v05.gd -- /some/dir    # screenshots of the bridge, islands, antennas, walls, underwater
godot --script res://tests/capture.gd -- /some/dir        # screenshots from several viewpoints
godot --script res://tests/capture_landmarks.gd -- /some/dir   # screenshots of the landmarks
godot --script res://tests/bench.gd                       # frame-time cost per feature
```
On Wayland, add `--display-driver x11 --disable-vsync` to the screenshot and bench scripts. The
compositor throttles windows that aren't in focus to 1 fps, and with vsync off Godot doesn't
wait for it.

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

Textures must be imported with mipmaps and VRAM compression (`compress/mode=2`,
`mipmaps/generate=true` in the `.import` files). Without them, distant surfaces read full-size
textures, which cost 7.5 ms of buildings alone on the UHD 630. After changing `.import`
settings by hand, delete the matching files in `.godot/imported/` and run
`godot --headless --import`; Godot doesn't notice settings changes on its own.

`tests/bench.gd` shows where the time goes. At 1600×900 the frame is limited by pixel shading,
not geometry: render scale 75% with FSR saves about 6 ms, while hiding the sea or the sea life
saves almost nothing.

Culling:
- **Render distance and haze**: the camera draws 520 m (`VIEW_DISTANCE` in `scripts/main.gd`).
  Depth fog starts at 30 m and is opaque just before 520 m, so whatever the far plane cuts off
  is already lost in the haze. It looks like Cape Verde's dry-season Saharan dust haze (*bruma
  seca*): warm beige fog, and a sky washed milky by the same colour, thickest at the horizon,
  with a glow around a dimmed sun (`haze_*`, `dust`, `sun_glow`, `sun_dim` in
  `shaders/sky_panorama.gdshader`; the fog colour and the sky's `ground_color` must match). Wide views over town draw 40-70% fewer draw calls and run 15-30%
  faster than with the old 1500 m. The dev menu's *Render distance* moves both together;
  *Fog start*, *Fog curve* and *Fog thickness* shape the haze.
- **Frustum culling**: everything is split into 64 to 96 m chunks, so the renderer skips what is
  off screen.
- **Distance culling** (visibility ranges): signs fade at 90 m, roof clutter at 220 m, plants
  under water at 70 m, fish at 55 m, gym/zoo/museum labels at 70 m, and so on.
- **Occlusion culling**: on (`rendering/occlusion_culling/use_occlusion_culling`). Each chunk of
  houses has an `ArrayOccluder3D` made from its walls.
- Flat terrain chunks (open sea bed, island plateaus) are two triangles.
- The zoo's animated characters only animate while the camera is near.
