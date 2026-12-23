# Changelog

All notable changes to Salandreas are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses
[Semantic Versioning](https://semver.org/) (0.x while it is a prototype).

On top of Keep a Changelog's types (Added, Changed, Deprecated, Removed, Fixed, Security)
there is one more, listed after Fixed:

- **Polish ✨**: feel and finish without new features or bug fixes (smoother animation, juicier
  feedback, nicer looks, better-tuned handling).

From 0.22.0 on, each release has a title about what it is for, with a little quip.

The version lives in `project.godot` (`application/config/version`) and shows on the
debug line in game (F1).

## [0.25.0] - 2026-12-23 — The Whole Island

All 216 km² of Sal, coast to coast: if it isn't exported yet, it's still where the map says it is.

### Added
- The whole island of Sal, about 30 × 12 km with 1.5 km of sea round it. Outside the 23 map
  exports the ground comes from the Copernicus GLO-30 elevation model (with the buildings taken
  out of it in the towns), and land and sea from the OpenStreetMap coastline
  (`tools/island_base.py`, `tools/real_coast.py`, `data/osm/sal.osm` from
  `tools/fetch_osm.py --island`). Santa Maria, Murdeira, Monte Grande, the north coast and
  everything between are there to drive to, on an 8 m grid with its own far terrain tiles.
- Two more map exports: the north and west rims of the Pedra de Lume crater
  (`tools/locate_dem.py` places them on the elevation model, 0.998 and 0.999 match).
- 364 km of the island's OpenStreetMap roads and tracks outside the exports, the EN1 to Santa
  Maria included: asphalt or dirt ribbons on the ground.
- The island's towns and villages from OpenStreetMap (Santa Maria, Murdeira, Palha Verde,
  Lomba Branca...) as zone names away from the exported area.
- The big map and the minimap show the whole island: hillshade, sea by depth, roads.
- SalInSal: a new "open data" category (17.8 km² from the exports, 202.4 km² from open data,
  0 invented); the scan covers the whole island.

### Changed
- The coast is the real one. The invented oval coast, its beaches, port and the ring road
  (Avenida Marginal) are gone.
- Heights are metres above the real sea: the game's y = 0 is the sea level (the exports agree
  with the elevation model to 0.1 m).
- The sea is only where the open sea reaches: the Pedra de Lume crater floor and the salt pans,
  below the sea level, stay dry. Swimming, diving and boats follow the same mask.
- The four islets moved off the island's tips, one each: the gym north, the zoo (with the palm
  sandbank) south, the museum east, the shooting range west. Suspension bridges reach the gym,
  zoo and museum from the shore; the range is reached by teleport pad.
- Ground no export covers takes the elevation model instead of made-up relief, eased onto the
  exports over 60 to 250 m.
- The big map zooms out to the whole island and keeps it on screen.

### Fixed
- The Pedra de Lume crater was cut in half by the old map edge and its invented sea: the whole
  bowl is there now, dry, with its salt pans.
- The big map picture could lag a zoom step or two behind the markers after fast zooming.
- The zone name falls back to the town nearest the middle of the map (Espargos), not the last
  town listed (Palmeira).

## [0.24.0] - 2026-12-21 — Off the Beaten Track

Coast to coast: Palmeira in the west, Pedra de Lume in the east, the whole runway in between,
and 10 km of desert in between with every car finally happy to drive across it.

### Added
- Five more map exports: the runway's south end and the ground west of it, the last piece
  south of the runway, Pedra de Lume on the east coast and Palmeira on the west coast. The map
  is now 10.5 × 5.8 km inside its sea (11 × 7 km with it), with 5,488 buildings and 171
  districts; runway 01/19 is there in full (2,996 m, its whole length in OpenStreetMap).
- Real roads across the ground no export covers yet, from OpenStreetMap: the EN3-SL-02 to
  Pedra de Lume, the Palmeira road and 65 km of other roads and dirt tracks, joining the
  exports' roads at their edges.
- The coast bends out round outlying villages and towns (Pedra de Lume, Palmeira) instead of
  drowning them in the corners of the island.
- `tools/locate_export.py`: finds where an export lies on Sal by matching its roads and
  buildings against OpenStreetMap and Google Open Buildings over the whole island, for exports
  with too few buildings to place themselves; the converter takes the result as a hint.
- Benchmarks: `tests/bench_handling.gd` (cornering grip, speed kept, braking from 100 km/h on
  road and sand) and `tests/probe_terrain.gd` (every vehicle flat out over the real island's
  sand and rock).

### Changed
- The Ferrarghini's maker is Jongola: "Jongola Ferrarghini" on screen and on its badge.
- Neighbourhoods count open desert at a seventh of its size, so the empty ground between towns
  gets big districts instead of hundreds of numbered "Bairro"s. Villages and outlying towns
  name their own district (Pedra de Lume, Palmeira).
- Made-up ground between exports stays at least 6 m above the sea (it had sunk into a 2.5 km
  lake once an export reached down to the shore).

### Fixed
- The game ran out of memory on the bigger map: the terrain collision was one non-square
  height map, which Jolt stores as a triangle mesh (about six times the memory of a square
  one). It's now square tiles of 513 samples.
- The game no longer locks up loading the bigger map with graphics on:
  - made-up ground away from roads gets a looser terrain fit (20 cm), and terrain chunks use
    Godot's compressed vertex format with no UVs: 8.2 → 6.3 million vertices, 586 → 414 MB
  - wild plants are grouped in 192 m squares and sea life in 128 m squares (57,600 and 45,100
    nodes at about 7 KB each down to a quarter), with longer view ranges so nothing near the
    camera goes missing
  - the world takes 450 MB less with graphics on; with the browser open the game now starts
    and runs, using some swap
- The bike tipped over in hard turns on sand and braked poorly (57 m from 100 km/h): its tyre
  forces now act through its centre of mass, as on a real leaning bike.
- The narrow quad no longer rolls over from cornering alone on flat ground (bumps, kerbs and
  slopes can still flip it).
- Map converter on a 10 km map: filling the gaps between exports took hours (now seconds, a
  coarse-to-fine fill); the OpenStreetMap and cadmapper alignments searched only 4 km from the
  map's corner and lost their match (the cadmapper one now matches 445 buildings, it was 44);
  the coast, mountain, islet and sea-bed steps built full-map arrays (3 GB for the coast
  alone) and made the converter crawl at its memory cap; they now work in bands or windows
  (the whole run peaks at 3.1 GB and takes 32 minutes). A broken coast loop now stops the
  converter instead of quietly deleting a town.

### Polish ✨
- Vehicle handling, grip and speed, much better everywhere and above all on dirt:
  - Top speed on dirt up 50 to 110 %: Dynamo 55 → 91 km/h, Aluguer 62 → 108, Hilo 107 → 155,
    Duna Cruiser 107 → 153, Brutus Monstro 91 → 136, Ventania 450 127 → 168, Ferrarghini 49 → 103.
  - Top speed on the road up 10 to 23 %, and 0-100 km/h 0.6 to 3 s quicker (Ferrarghini 2.1 s).
  - Cornering grip 1.4 to 2.0 g on the road and 1.4 to 2.3 g on sand (was 0.7 to 1.7 g).
  - Braking from 100 km/h in 26 to 38 m (17 m in the Ferrarghini).
  - A yaw assist (GTA-style) turns the car towards where the front wheels point, so it turns
    in sharply and catches its own slides; it's off under the handbrake, so drifts still work.
    The wheel turns in and straightens faster.
  - The bike corners at 1.8 g (was 0.7 g).

## [0.23.0] - 2026-12-17 — Cleared for Take-off

The airport arrives, the map stretches south to meet it, and the town gets something fast
enough to use the runway: the Ferrarghini. Mind the tree pits on the way.

### Added
- Four more map exports: north-east of town, east of it north of the telecom hill, the
  airport, and the ground south of the airport. The map is 4.3 × 5.9 km with 4,990 buildings
  and 156 named districts.
- The airport, from OpenStreetMap: runway 01/19 (about 2 km of it so far; the rest is past the
  map's south edge), 7 taxiways, the apron with 7 stands and 4 holding points, all levelled.
  Runway markings (threshold stripes, "01"/"19", touchdown and aiming-point bars, centre and
  edge lines), yellow taxiway lines, holding lines and stand lead-ins, white edge lights,
  green threshold lights, blue taxiway lights, and a windsock at each end. Vehicles grip on
  all of it, and it is on the minimap and the big map, with its own district.
- Land cover on the ground, from OpenStreetMap: rippled sand, scrub, cracked bare rock, quarry
  gravel, white-and-pink salt pans, farmland, wetland and shingle.
- Road paint and one-way streets, from OpenStreetMap: 194 one-way roads that traffic respects,
  roundabouts run anticlockwise, and on the 241 asphalt roads dashed centre lines, edge lines
  on main roads, arrows and lane dashes on one-ways, and 4 zebra crossings. Espargos's
  cobbled streets stay bare.
- The Ferrarghini, a mid-engined supercar after Ferrari and Lamborghini: scissor doors, slit
  headlights, louvred engine cover, side intakes, a rear wing, a diffuser and four tailpipes.
  Four-wheel drive, 0–100 km/h in 2.7 s and 305 km/h flat out, and hopeless off the tarmac
  (about 50 km/h on sand). Two are parked in town, about one traffic car in 13 is one, and it
  has a pin in the museum.
- Tree pits: street palms and trees on sidewalks and between carriageways stand in a
  stone-edged pit of dark soil, carpeted with small green bushes; round or square, one shape
  per street. About one pit in five has no tree and is planted with flowers instead (159
  pits: 143 with a tree, 16 with flowers).
- Photo textures (Poly Haven, CC0) for the ground that was a plain colour: the bare stony
  plains get cracked dusty ground with pebbles (two scales blended, so the tiling doesn't
  show), the runway dark cracked asphalt, the taxiways lighter worn asphalt, and the apron
  pale concrete slabs, 5 m each with sealed joints, every slab a little different.
- Big map: zoom out to the whole island, blips for parked vehicles, weapons, health and
  armour pickups, and a legend with six layers to switch on and off (keys 1–6), saved between
  sessions.
- `tests/bench_cars.gd` (0–100, top speed on road and sand for every vehicle),
  `tests/bench_map.gd`, `tests/bench_mem.gd`, `tests/capture_v23.gd`, `tests/capture_v24.gd`,
  `tests/capture_lean.gd`, `tests/capture_sea.gd`, `tests/capture_ground.gd`;
  `tools/osm_ground.py`, `tools/osm_roads.py`, `tools/road_snap.py`.

### Changed
- Every vehicle has its own handling on the road and off it, and its own air drag, and the
  top speeds went up: Dynamo 109 km/h, Aluguer 139, Hilo 174, Duna Cruiser 163, Monstro 124,
  450 EXC 164 (measured on the flat).
- Wild vegetation follows the land cover instead of one density for the whole island: bare
  stony plain gets about one bush every 300 m² (a little more along roads), sand gets
  succulents and tufts of grass, salt pans and wetland nothing; mapped scrub keeps the old
  density. 225,000 bushes became 21,000 and 286,000 grass tufts 39,000.
- Stuck traffic gets itself out: after 2–5 s of patience a driver overtakes if the other lane
  is clear, a few seconds later squeezes past with less room (honking), and after about 10 s
  more backs off and turns round.
- The big map draws its borders, names and blips only when you zoom (dragging slides them),
  skips names that would overlap, and the world stops rendering behind it while it's open.
- Lighter world: roads 10.4 M → 1.6 M vertices, terrain 6.9 M → 2.9 M (coarser on flat
  ground, full detail under roads), the hidden sea under the island removed, one copy of the
  map data instead of three. Scene 312 → 190 MB, graphics memory 1.44 → 0.88 GB, triangles
  per frame 5.9 M → 3.6 M.
- More made-up Sal place names, so every district on the bigger map has a proper name.

### Fixed
- The exports drawn since 11 December were 4.4 % too big (the web map projection at Sal's
  latitude): the converter scales them back, and the telecom hill from 0.22 is its true size.
- An export with few satellite footprints to match (the airport) can still be placed when the
  fit is unambiguous.
- 143 road ends that stopped short of the road they meet now join it, so traffic finds the
  junction instead of turning round.
- The districts step no longer tries to take 17 GB of memory on the big map (it works in
  batches, under 0.5 GB), and a brute-force coastline step that took most of an hour now
  takes seconds.
- Road numbering after cutting the runway through a road (67,000 bake errors), and bushes and
  stones on the runway and apron.
- Big map dragging lag.
- `sea.tres` had grown to 115 MB (the sea's height texture written into it as text), more
  than GitHub takes: the texture is now its own compressed half-float file
  (`sea_heightmap.res`, 10 MB) and the material 1 KB.

### Polish ✨
- The Ferrarghini's seats sit low enough that the headrests stay under the roof.

## [0.22.0] - 2026-12-12 — Kerb Your Enthusiasm

Cars take kerbs in their stride, the player can dig deep for a sprint (and run out of breath),
and the hill east of town gets a telecom tower you can see from everywhere.

### Added
- Double-tap sprint (press, let go, press and hold within 0.3 s): 25 % faster running and
  swimming, using breath three times as fast as a plain sprint.
- One breath for everything: sprinting on land or in the water uses it (20 s of plain
  sprinting on a full breath), holding it under water uses it, and it comes back at rest. Run
  it out on land and you are out of breath: jogging only, the bar blinking, until a third is
  back.
- The O2 bar is also the lungs bar: light blue with bubbles in the water, pink with a pair of
  lungs on land while you sprint or get your breath back, then it fades away. Hopping in and
  out at the shore the value never jumps: the look changes a second after you are out, as a
  cross-fade.
- A 73 m telecom tower on the hill east of town, beside the station buildings up there: a
  four-legged lattice in red and white bands, cross-braced, a ladder and cable tray up one leg,
  railed platforms with sector panels and microwave dishes, red aviation lights halfway up and
  on top, a whip mast; at its foot a fenced compound with the equipment shelter, a generator
  and the cable bridge into the tower. No fade-out: it shows from all over town.
- Two more map exports: the hill east of the centre and the ground between it and town (the
  map is 4.4 × 4.1 km, 4468 buildings, 119 km of road).
- 50 more Sal place names for the districts (every district has a name again; 43 were
  "Bairro 65" and the like).
- `tests/test_v22.gd`; `tests/probe_curb.gd` takes `SPEED`, `DIST`, `ONLY`, `PROFILE`,
  `TRACE` and `TANG`, and reports what a stuck car is up against and where it sparked.

### Changed
- Wheels feel the ground along the front of the tyre (five rays across the tread, two more
  ahead of it at speed), not only under the axle: a tyre meets a kerb with its round front and
  rides up it. A step up ahead (4 to 45 cm; taller is a wall) gives that corner the lift it
  needs to be on top when the axle gets there, for a little speed: every vehicle gets up a
  kerb from a standstill and at 25, 40 and 60 km/h, straight on and at 45° and 25°.
- Springs stiffen in the last part of their travel: a heavily loaded axle (a steep street,
  braking, a kerb) keeps travel in hand instead of bottoming out and dragging the bodywork.
- The car bodies' lower edges are chamfered like real bumpers and sills (approach and
  departure angles), so a kerb or a crest meets a slope, not a corner.
- The bump stops inside the wheels never throw sparks (they are the tyres bottoming out); a
  bike's are smaller, so leaning into a turn doesn't drag them on the road.
- A kerb lifts the near corner from halfway to the axle's middle, not from the wheel: the quad
  no longer tips over taking a kerb at 25°.
- A wheel only stands on ground that faces the way the car's up does: a car on its side or on
  its roof no longer "stands" on a wall or gets a kerb lift.
- The map grew east and is centred again: every place moved by (−471, −15) in game
  coordinates (the pitch reported at (−591, −501) is at (−1069, −511) now).
- Map exports that touch the rest of the map only at a corner are placed by their trees
  (same source as the other exports), or on the satellite footprints by the best fit rather
  than the raw vote.

### Fixed
- Cars threw sparks and stopped dead trying to get up onto a sidewalk.
- Traffic lanes ran under the ground on long straight streets over a hump (only their end
  points were on the ground): anyone placed on a lane there started inside the hill and fell
  through the world. Lanes now get a point every 8 m, lifted onto the ground.
- Quads and bikes could be parked on a 17° slope: their spots must be flat over the whole
  footprint now, not just at the middle.
- Trucks and cars no longer drag their bodywork on steep streets (see the springs above), and
  hitting a tree or a palm does not throw sparks.
- Tests that set up in front of the start street (the town moved under it): the car damage
  tests run on the stadium pitch, thrown-weapon victims stand on the ground, the hit marker
  test picks someone standing.
- Pitches drawn across a road (the one by Rua 5 de Março, and a handful more): they slide up
  to 12 m to get clear of the roads, sidewalks and houses, keeping their size, and only then
  are cut back (one squeezed between two roads is gone). They are fitted again once the ring
  road and the coast have moved the roads.

## [0.21.0] - 2026-12-10

### Added
- The east of town: two more map exports merged, the east edge of Espargos along the Pedra de
  Lume road (Lomba, Curral Velho and more new neighbourhoods) and the ground south-east of the
  centre. Both share buildings with the map and were aligned on them (104 and 41 matches, 17
  and 68 cm off). The map is now 3.4 x 4.2 km with the sea: 4255 buildings, 110 km of road.
- A wake behind a swimmer on the surface: churned water at the shoulders opening into two
  foam lines that spread and fade (stronger when sprinting), lying on the waves.
- Breath bubbles under water: a small exhale of a few bubbles every 2-3 s (now and then a
  single one) from the mouth, wobbling up and popping at the surface.
- Palms all over town: rows of palms on the sidewalks of the busy main streets (about every
  16 m, none at junctions or against walls), the trees in the squares and along main roads are
  palms, and about one in five garden trees; the beach palms grow in clumps of two or three.
  A second kind, the date palm (straight, stout, scaly trunk, a dense crown of stiff fronds
  with the old ones hanging dry, a clump of dates), joins the coconut palm.
- Three scramble routes up Morro Curral that are always there (corridors where the cliff
  bands break), besides the road and the trail.
- `tests/probe_curb.gd`: every vehicle driven at a real stretch of sidewalk from a standstill,
  straight on and at 45° and 25°, gently and flat out (DIST=0.6: nudging up from the kerb).

### Fixed
- A parked bike crept along slowly on flat ground (its upright stabiliser kept it awake): on
  its stand it now stays put.

### Changed
- Swimmers ride the waves: the sea shader and the game share one wave clock (`SeaWaves`, the
  global shader parameter `sea_time`), so the swimmer floats on the swell that is drawn and a
  crest no longer washes over the head. Swimming along lifts the body to the surface (the
  flat swim pose had the head about 30 cm under water).
- Cars get up onto sidewalks more easily: first-gear pull at walking pace on the road (1.7x
  the engine at a standstill, easing off by 10 km/h). A heavy truck crawling at a kerb where
  the street slopes (the step there is over 20 cm) used to stall against it; across 40 random
  sidewalk spots the Dynamo now climbs 38 (the other two have a wall behind) and the Hilo 40.
- Morro Curral's rock no longer changes when the map grows: its noise comes from a fixed
  square around the peak (it came from the whole map grid, so every new export reshuffled the
  cliffs, and this time closed every way up).
- The player starts on a main street with at least 12 m of open ground around (the bigger map
  had moved the start between two walls).
- The hospital is the real Hospital Ramiro Figueira (in the new east export): a building
  named as a hospital or health centre now beats a bigger clinic.
- The Sal in Salandreas page has the v0.21 scan; the east square is done, north-east is next.

## [0.20.2] - 2026-12-09

### Polish ✨
- Climbing with the arms open: hanging from a ledge the arms make a V with the hands wider
  than the shoulders (they reached almost straight up, side by side), and pulling up onto a
  ledge plants the hands about 0.65 m apart.

### Fixed
- Pulling up onto a ledge crossed the arms: each hand went for the other hand's spot.

## [0.20.1] - 2026-12-09

### Changed
- Vehicles climb steep hills: every vehicle now takes a 35° slope off the road (truck about
  13 km/h, van 18, quad 32, Hilo and Duna Cruiser about 30, bike 46) and the two 4x4s 40°
  (about 25 km/h); only Morro Curral's rock is steeper than that in many places. The truck
  and the van were stuck below 20°: off the paved road their front axle now drives too
  (part-time 4x4, rear-wheel drive on the road as before), all vehicles got low-range pull
  at a crawl, and more grip and power on loose ground. The quad sits lower (it reared over
  backwards on steep climbs).
- The zoo's aquarium is open on top with a stone rim: climb onto it from the 1 m step round
  the tank, drop in among the fish, and climb back out from inside (it had a glass lid you
  could stand on, but got you stuck if you ended up inside).

### Fixed
- Climbing the aquarium's plinth put you half inside the glass, and you came out on the
  inside of the tank; the glass now blocks from both sides and the step is wide enough to
  stand on.
- A wall face that is solid from both sides could make a ledge grab look for the top on the
  wrong side of the wall: grabs now always take the side facing the player.
- The wanted level filled the log with errors (four times a second) once a cop had been
  removed: the list of cops is now cleaned without a typed filter.

## [0.20.0] - 2026-12-09

### Added
- The map grew to six topographic exports: one stretching it about 400 m further west, towards
  the airport fence, and one south of the centre (aligned on the 258 and 28 buildings they
  share with the map, 3 to 31 cm off). The map is 2.5 × 4.1 km with the sea (was 2.4 × 3.2),
  with 4.5 km² of real ground (was 3.1), 3640 buildings and 93 km of roads. 26 more real and
  Kriolu-flavoured district names (Monte Vermelho, Rocha Salina, Baía da Fiura, Lomba,
  Covoada…) so every one of the 59 districts has a proper name.
- The Boca Bedj, Cape Verde's homemade guns ("old mouth" in Kriolu), in two variants: a
  pistol (handgun class) and a shotgun (9 pellets). Pipe on a plank, wire lashings, tape, a
  nail on a strip of inner tube for the striker, all rusty. One round a magazine, the slowest
  reloads in the game (3.4 s pistol, 4.2 s shotgun), a big kick and a cloud of powder smoke; deadly up close, next to harmless across
  the street (full damage to 4 / 3 m, a tenth by 14 / 12 m). Pickups around town, in the
  desert and at the shooting range; their own icons and sounds.
- A shotgun class on the weapon wheel (9 slots).
- Vehicle damage, GTA style: cars have health (1000; trucks more, the quad and the bike less)
  and lose it to bullets, explosions, fire under them and hard crashes. The engine smokes
  white, then black (and loses power), then catches fire and blows up about 6 s later. A car
  left on its roof (with someone in it) catches fire. The explosion hurts and throws
  everything around it and sets off the cars around it, by the gap between the bodies: under
  1.5 m they go up with it at once, under 5 m they catch fire and go up 6 s later, out to 9 m
  they're left smoking (up to half their health). Grenades measure to the nearest point of a
  car's body too, so one against the door hits hardest. The wreck is thrown up, charred black, burns and smokes, and
  can't be driven. The driver is blown out (the player, almost always WASTED) or killed;
  traffic drivers stop and run from a burning car.
- Flip a car back over: next to a car lying on its side or roof, "Press F to flip the Nakato
  Hilo back over"; the player leans into it and pushes it back onto its wheels.
- A running slide: crouch while running and the player drops into a feet-first slide, leaning
  back with sand flying, carrying the run's speed (about 8 m from a sprint), steerable a little;
  a jump gets out of it. Q still rolls.
- People fight back: punch or club someone and, unless you've got a gun out, most of them
  (the hot-headed 60 %) put their fists up, close in and throw jabs and crosses at you (5–9 HP
  a hit, a shove and a camera knock), until you're 28 m away, they're badly hurt (then they
  run), or about 30 s go by. Gunfire sends most of them running; only the toughest keep
  swinging.
- A red flash at the screen edges when you're hurt, and a slow red pulse while health is low.
- A soft tick with each hit marker, a brighter double note for a kill.
- Throwing arc: aiming or winding up a throwable shows where it will fly, a dotted arc to the
  first thing it would hit (worked out with the same gravity and air drag as the real throw),
  with a ring where it lands, as wide as a grenade's blast or a Molotov's fire.
- Throw aim assist: with a person or a car within 7° of the aim, in sight and in range, the
  throw locks on (the arc turns red) and is thrown just hard enough to land at their feet,
  whatever the wind-up.

### Changed
- The weapon wheel's slices are slimmer (95 px deep at 1080p instead of 170) and the weapon
  icons in them bigger (100 px, 112 for the highlighted one, from 84); the count sits in the
  icon's corner. The icon in the HUD's weapon box fills it (it was inset by 12 %).
- Minimap: the border ring is thinner and the blips out of range sit centred on it (about
  three times as wide as the ring) instead of just inside it; every blip is about 25 % bigger, and N
  sits on the ring too.
- Cars are no longer kept on their wheels: the tyre forces act lower (25 % of the way to the
  centre of mass instead of 65 %), the speed downforce is a third of what it was and the quad
  lost its roll stabiliser, so kerbs, ramps, crashes and blasts can roll them. The bike is only
  balanced while ridden or standing parked. An empty car on its roof no longer catches fire
  (one with someone stuck in it still does).
- Explosions rebuilt in layers on new sprite sheets (`tools/make_fx.py`, our own pixels, no
  downloads): a white-hot flash, a fireball over a darker rolling body, a column of black
  smoke drifting with the wind, sand thrown out in a ring, a shockwave over the ground, spark
  streaks, tumbling debris and a flickering light. Close by the camera shakes and the view
  kicks out.
- Fire: licking flames (a 16-frame flipbook) instead of round puffs, with black smoke and
  embers rising off Molotov fires and burning cars.
- Camera shake is smooth (a few sines with a little roll) instead of frame-to-frame jitter.
- Heavy guns (sniper, Boca Bedj) kick the camera a little when they fire.
- Off-road driving is realistic: away from paved roads each vehicle has its own top speed
  (truck about 50 km/h, van 60, Hilo and Duna Cruiser about 100, quad 90, bike 110), a power
  limit, so a steep climb is slow going (the 4x4s take a 20° slope at about 40 km/h and 30° at
  about 28), and low-range pull at a crawl for the 4x4s. The two-wheel-drive van and truck
  manage 10° hills easily and 15° slowly, and stall on 20° loose ground. Paved roads are
  unchanged.
- Pickups turn and bob more slowly (0.9 rad/s instead of 1.6).
- Each throwable has its own arc: grenades are lobbed high (about 3 m above the hand on a level
  throw, where a stone rises 0.7 m), Molotovs a little lower, bottles and stones thrown flat.

### Fixed
- Where two topographic exports meet, roads stopped at the seam or missed the road on the other
  side by a few metres. Every road cut by a seam now joins the road it continues as (on a
  smooth S-curve, even when the two are offset sideways) or, failing that, the road straight
  ahead of it (a T-junction). Roads the exports cut off at the outer edge carry on through the
  made-up land to the ring road. The ground along the seams no longer steps up or down (up to
  5 m) in a straight line: it is eased over 40 m each side. 24 buildings stood twice on a
  seam, inside each other (one export's copy cut in half by its edge, the other's whole): the
  cut copy is gone.
- Since the map grew, everything taken from OpenStreetMap sat about 280 m off: the stadium,
  the squares, pitches, fuel stations, the hospital, police station and other tagged buildings,
  real street names and the place names (Morro Curral's summit trail started in the wrong
  place). Lining OSM up with the map took the single best guess of the offset, which was a
  coincidence among six exports' worth of buildings (66 matched) and outside the range searched
  for the real one. Now the strongest few guesses are each refined over a wider range and the
  best wins: 615 buildings match, 0.9 m apart. The same goes for the map that gives roads their
  class.
- Districts by the long southern beaches were up to 75 % bigger than the rest: the balancing
  didn't count the beach and road land they take over at the end. It does now (all within
  25 % of the mean), and large empty blocks are cut finer so it has room to work.
- The stadium car park needed a patch of land closed in by roads across from the gate; with the
  map grown that patch opened up. Out in open land it now goes on clear ground in front of the
  gate.
- Parked cars slid slowly downhill, sideways across a slope most of all: the handbrake let the
  rear tyres slip sideways (it's what makes handbrake turns work) and the tyres only damped
  movement instead of holding. Standing still, tyres now hold against the slope; parked cars
  don't move on a 15° hill. (Their masses were already realistic: more weight pulls downhill
  as much as it adds grip.)
- A car's explosion put its effects (flash light, scorch, debris) inside the node that holds the
  vehicles, which broke code walking through the vehicles.
- Particle bursts (blood, bullet puffs, explosions, the bottle's glass) went off at the
  world's origin for their first frame and never showed where they belonged: physics
  interpolation moved them from where they were created. They are now placed first.
- Explosion and fire particles were always drawn 1 m across whatever their size (billboards
  dropped the scale).

### Polish ✨
- The weapon wheel's slices and the HUD's weapon box are shaded with a gradient of the weapon's
  colour (lighter at the rim, darker towards the centre; lit from the top in the box, with
  rounded corners) instead of one flat colour.

## [0.19.0] - 2026-12-08

### Added
- The north of town: two more map exports (Alta Santa Cruz, Hortelã de Cima, Ribeira Funda
  and the north-west): land 2.15 → 3.61 km², buildings 1,673 → 3,284. They don't
  overlap the old map, so the converter places them on Google Open Buildings (2 m median)
  when an export shares no buildings with what is already merged; exports are now aligned
  on everything merged so far, not just the first. Roads cut at an export's edge are joined
  to their continuation across the seam (12 joins).
- Hit markers: an X when a bullet hits someone, an X with a dash on either side for a
  headshot, red when the shot kills.
- A centre dot (white, black rim) on foot when not aiming, so you know where the middle of
  the screen is.
- About twice as many parked vehicles, 54: eight of each car in town (30 m apart), four quads
  and four bikes off-road, plus the car park, the gym and the desert ones.

### Changed
- Blockout textures twice as coarse: 50 cm squares, 2 × 2 = 4 to the square metre (each
  four times the area it was). Walls are 6 × 6 squares a storey, dev floors 4 × 4, crates 2 × 2.
- The HUD and all the text on screen scale with the window (canvas_items stretch, designed
  at 1600 × 900); the 3D still renders at the window's own resolution.
- Wanted stars are hidden when nobody is after you, and blink white (not dark) while the
  police search and after a change.
- The neighbourhood name is purple.
- The aiming reticle opens much less with each shot (recoil bloom 0.6 → 0.25 of the gun's
  spread, and it builds up less).
- A car nobody is in (you jumped out of it moving) slows down like a car off the throttle,
  stalled in gear: about 4 s and 30 m from 50 km/h instead of 15 s and over 100 m.
- The museum's scale model has no vehicle legend beside it any more (the pins stay).
- 38 neighbourhoods instead of 23, all with real names: the town's own (OSM) first, then other
  places of Sal in their real direction from Espargos (Palmeira, Buracona, Monte Grande, Feijoal,
  Igrejinha...). The hand-placed names are now measured from the OSM "Espargos" point, so they
  stay put when the map grows. Two near-duplicates (Alto Santa Cruz, Chã de Matias next to
  OSM's Alta Santa Cruz and Chã Matia) are gone.
- The north is lower ground, so the map's zero (the sea) dropped by 11 m: the old town and the
  south coast stand that much higher above the sea, and the bridge to the islets is taller.
- `meta.json` lists each export's frame in game coordinates (`export_frames`).

### Fixed
- Neighbourhoods named "Bairro 25" when the real names ran out, and the location font (the
  Chapter Twelve demo) drawing a licence notice for every digit: names with digits (África 70)
  use the HUD font.
- `test_weapons`: its test pedestrians now stand in open ground (the car parked by the start
  was taking the shots). `test_mountain` starts its climbs relative to the summit.
- A fall can't hurt more than its height: landing speed is capped by the height fallen, so
  slow motion (the weapon wheel) or a long frame never turns the same jump into more damage.

## [0.18.0] - 2026-12-08

### Added
- The nightstick: a melee weapon with an overarm swing. Police carry it at one star: stop or
  walk next to a cop and you're BUSTED, keep running and they club you. A dead cop drops what
  was in the hand.
- Weapon classes, as in GTA SA: hand, melee, handgun, SMG, rifle, heavy, sniper, thrown. You
  carry one weapon of each; another weapon of a class you have isn't just taken: "Press F to
  swap the Grenade for the Molotov" drops yours, with what's left in it.
- Each weapon has its own colour on the HUD slot and the weapon wheel, so two weapons of one
  class look different.
- New weapon icons, white with a black outline, cut out of the icon sheets (`tools/icons.py`).
  WEAPONS-TODO.md lists candidates for more weapons by class, to decide later.
- Traffic that gets stuck (a curb, a wall, sand) backs off and heads for the nearest road.

### Changed
- The wanted level wears off on a timer from the last crime: 20 / 30 / 45 / 60 / 90 s a star by
  level, twice as fast out of the police's sight. It used to drop only when out of sight.
- The weapon wheel has one slot per class (8) instead of one per weapon.
- The HUD is 30 % bigger: weapon, bars, money, stars, the radar and the speedometer. The wheel
  is bigger too.
- Cars are 12 % bigger all round (the quad and the bike aren't), so the driver's head and feet
  stay inside.
- Traffic drives at different speeds: most about the limit, one in five slower, one in ten
  faster; trucks and vans slower.
- Gentler collision ramps on curbs (about 15° instead of 28°, gentler still at the ends of a
  sidewalk), so cars ride up onto the pavement instead of catching on it.
- Shooting near a cop is one star at most on its own.

## [0.17.0] - 2026-12-08

### Added
- Police and the wanted level (GTA San Andreas). Crimes give stars: killing someone is one on
  its own, hurting people, carjacking and shooting near a cop add up, a cop seeing it counts
  double, and hurting or killing a cop is far worse.
- Policía Nacional officers on foot, in uniform with a pistol: about one in ten people on the
  streets, and 2 / 4 / 6 / 8 more come after you by star level.
- One star: they chase and arrest you. BUSTED: the screen greys out like WASTED and you're let
  go outside the police station, weapons taken, a fine like the hospital bill.
- Two stars and up: they stop at range and shoot, worse aim far off and at a moving target,
  less damage in a vehicle.
- Out of their sight the stars blink while they search, and one goes after 10 s + 5 s per star.
- Cops on the radar: dots flashing red and blue, inside the radar only.
- A dead cop drops a pistol along with the cash.

## [0.16.6] - 2026-12-08 (released together with 0.17.0)

### Added
- Punching on the move (Vice City): LMB while running throws a jab, then a cross, over the
  upper body without stopping (you keep 80 % of your speed). Standing still it's the rooted
  punch as before; the fighting stance keeps its three-hit combo.

### Changed
- The corner text shows only the area name now, no street names. Vehicle names use Bank
  Gothic and area names Chapter Twelve, when those fonts are in `assets/fonts/` (not in the
  repository; see CREDITS.md), otherwise the HUD font.
- Lighter on foot, closer to Vice City: getting going, stopping and turning are about half as
  quick again (90 / 80 m/s², turning ×1.5), and more steering in the air.

### Fixed
- The radar dish's bowl cut through its own drum and counterweight: it sits higher on its boom
  now, the counterweight hangs behind on an arm. The roof under it flickered (a trim band's top
  was level with the roof).
- The road junction below the antennas (about -95, -229) broke up into jagged pieces with a
  cut wall: the two map exports met there with a 2.8 m step in the ground. The heights of the
  two exports now cross-fade over 50 m of their overlap, so there is no step along the seam.
- Reviving the player some other way during WASTED (dev menu, scripts) left the game in slow
  motion and later sent them to hospital anyway. The screen now stands down.

## [0.16.5] - 2026-12-08

### Added
- Strafing: aiming a gun or in the fighting stance, the legs now turn towards the way you
  walk while the chest, arms and head stay on target (the animation library has no strafe
  clips, so the hips are turned and the spine turned back, `strafe_warp.gd`). Walking
  backwards plays the walk in reverse.
- Reloading on the move: the reload plays over the upper body while walking, jogging or
  sprinting, not only while aiming, and follows the reload's own timer the same way.

### Fixed
- People's animations snapped instead of blending: every change of clip jumped to a random
  point (meant only to keep crowds out of step), which also started one-off clips such as
  getting up halfway through. Now only the first looping clip starts at a random point.

## [0.16.4] - 2026-12-08

### Changed
- Ilhéu da Palmeira has no map marker any more (it's meant to be found).
- Controls on foot are snappier: quicker to get going (62 m/s² instead of 40), to stop (52
  instead of 30) and to turn (the body turns about 40 % faster, and faster still while aiming).
- Vehicles respond quicker: more pull from the engine and the brakes (top speeds unchanged),
  more engine braking off the throttle, and the steering turns in faster and straightens
  quicker when you let go.

### Fixed
- After running through a reload and aiming again, the reload animation picked up where it had
  stopped, so the gun fired while it still looked like it was reloading. The animation now
  follows the reload itself: it stops when the reload is done and restarts for the time left if
  you aim halfway through one.

### Polish ✨
- Pickup rings blink more slowly (a 1.9 s beat) and fade in and out softly instead of
  switching on and off.
- Animation transitions ease in and out instead of a straight blend, and are shorter: 0.14 s
  between walking, aiming, the fighting stance and crouching, 0.08 s into punches, rolls and
  jumps, 0.2 s landing back into a run.

## [0.16.3] - 2026-12-08

### Changed
- Pickup rings stand round the item and always face you (Vice City), instead of lying on the
  ground: two rings that come and go in turn (outer, both, inner, none) round weapons, health
  and armour, one steady ring round cash. They are tinted inside and glow (bloom).
- People are tougher: 100 health instead of 40 (about four pistol shots to the body). Being
  run over and burning hurt them more, so those still kill as before.
- Money falls out of the dead in up to four bundles round the body, more for bigger sums.
  Most people carry $20–120, some $150–400, and a rare few $500–1500.
- The weapon stats card only shows while the weapon wheel is open, for the slot you point at.
- Bigger weapon icon on the HUD.

### Fixed
- A dead body kept making blood pools, a new one every frame. Now there is one, it grows once
  and stays.
- Bodies piled up: the dead are cleared away after two minutes, or once you are 100 m off,
  together with their blood pool.

## [0.16.2] - 2026-12-08

### Added
- Shooting range on its own islet, Ilhéu da Carreira de Tiro, reached by teleport pads from
  town and the other islets (red pads, and a target blip on the maps). Eight lanes with paper
  bullseyes at 10, 25, 50 and 75 m, steel poppers that fall when hit and stand back up, an
  earth berm, a throwing pit with loose crates, and a pickup of every weapon plus health and
  armour behind the firing line that comes back after 3 s. Also in the dev menu's teleports.
- Blood: a red mist and droplets where a bullet hits someone, spatter on the ground, a big
  spray when someone is run over, and a pool slowly spreading under the dead.
- Weapon stats card at the bottom right while holding a weapon: damage, fire rate, accuracy
  and range with bars, magazine size, most you can carry and reload time.
- Fists: LMB throws light punches (jab, cross) freely, without the fighting stance or a
  target. The hook that knocks people down still needs the stance.
- Body parts collide with each other on ragdolls (the WASTED player and dead people), and the
  hands and feet have their own bodies.

### Changed
- Pickups look like Vice City's: a soft neon glow lying on the ground, two rings that blink
  on-off-on under weapons, health and armour, and a single steady ring under cash.
- Ammo on the HUD is the clip and what is left in reserve ("17 / 51"), not the total.
- Each weapon has a most-you-can-carry (pistol 255, SMG 500, assault rifle 360, LMG 600, sniper
  50, 10 grenades, Molotovs or bottles, 12 stones).
- Guns are more accurate, and walking while aiming costs much less accuracy (×1.3 instead of
  ×1.8).
- Bullet tracers are brighter and thicker (a white-hot core in a yellow glow) and show on more
  shots.
- Bailing out of a moving vehicle hurts much less (1 HP per m/s over 8 m/s, 25 at most), and
  armour takes it first.
- The hospital takes $100 for patching you up, never more than half your money.
- People walk slower (about 1 m/s) and carry more money ($20–120, sometimes $150–400).
- Calçada stones (the pickable rocks) are bigger, chipped and uneven, in white, grey or
  blue-grey.
- The Monstro quad's rider sits with the legs wide apart, outside the fenders.

### Fixed
- People walked backwards.
- The player could stay alive at less than 1 HP: anything under 1 now counts as 0, WASTED,
  then the nearest hospital.
- Trees from the map data standing in the middle of roads (142 of them); trees and palms now
  keep off the carriageway.
- The WASTED body sank through the floor (thicker limbs, hands and feet with collision).

### Polish ✨
- Climbing up a ledge: both hands grip the top while the body pulls up, instead of arms flung
  open.
- Weapon pickup glow and tracers ignore fog, so they read from far away.

## [0.16.1] - 2026-12-08

### Added
- Shift while aiming swaps the camera to the other shoulder (and back).
- The sniper rifle zooms in with the mouse wheel while aiming (still no scope): the view
  narrows down to 7°, mouse turning slows with it, and the player is hidden when zoomed in
  tight. Letting go of RMB zooms back out. Away from the sniper the wheel still switches
  weapons.

### Changed
- HUD laid out like San Andreas: the weapon in a rounded square slot with the ammo under it,
  thinner bars right-aligned beside it with armour on top (only drawn while you have some) and
  health under it, then the money and the wanted stars.

### Fixed
- Speedometer: the rev bar ran into the speed digits and the "0" on the dial.
- Dev menu: Tab after changing a setting moved to the next setting instead of closing the
  menu. Tab now only opens and closes it.

## [0.16.0] - 2026-12-08

### Added
- Weapons, GTA San Andreas style: a pistol, an SMG, an assault rifle, a light machine gun and
  a sniper rifle. All fire from the hip or from the over-the-shoulder aim; the sniper has no
  scope. Hold RMB to aim: the camera moves over the right shoulder and closer, a crosshair
  appears, and the player turns with the camera and only walks (slower with the rifle and the
  LMG). LMB fires at the crosshair; without RMB it fires from the hip with a wider spread. The
  SMG, rifle and LMG keep firing while LMB is held. R reloads, an empty clip reloads by itself,
  and the mouse wheel switches between the weapons carried.
- Throwables: grenades (3 s fuse, then a blast), Molotov cocktails (break on impact and set the
  ground on fire for 9 s), empty bottles (break on impact) and calçada stones (the white
  basalt cubes of the sidewalks; they hurt when they land fast and then stay on the ground).
  Hold LMB to wind up, let go to throw: the longer the hold, the farther it goes.
- Weapon wheel on the middle mouse button: hold it, time slows to a quarter, move the mouse
  towards a slot and let go to pick it. The ten slots show the weapon's icon and ammo, the
  middle its name and clip / reserve. Weapons you don't carry are greyed out.
- Explosions: a fireball, smoke, debris, a flash of light, a scorch mark and a camera shake.
  They hurt and throw people (ragdolls), the player, cars, crates and bodies within 7 m, and
  everyone near hears it and runs.
- Fire: people who walk into it, or are hit by a Molotov, burn for 5 s and run. The
  player loses health standing in it.
- Shots: a ray from the camera through the crosshair, stopped by anything between the gun and
  the target. Bullets hurt people (three times the damage in the head), push cars, crates and
  bodies, and break glass.
- Shot effects: muzzle flash (bigger for the bigger guns) with a flash of light, a tracer, brass
  casings that bounce and lie on the ground for 8 s, recoil, bullet holes in walls and cars,
  dust, sparks off cars and blood off people. The shots, explosion, breaking glass, throw,
  fire, dry click, reload, pickup and cash sounds are all synthesised.
- Pickups the way Vice City did them: the item spins above two dashed neon rings that turn in
  opposite directions (cyan for guns, orange for throwables, red for health, blue for armour,
  green for cash). 53 of them: a pistol, a heart, armour, bottles and stones near the start,
  40 on town sidewalks and 8 out in the barren lands. They come back after 45 s. Health and
  armour pickups stay put while yours is full.
- Everyone killed drops cash ($5-45) a moment after they fall, whether shot, punched, run
  over, blown up or burnt. It lies there for a minute.
- Everyone within about 45 m of gunfire runs away. People standing about head for the nearest
  sidewalk first.
- Aiming animation: the arms follow the crosshair up and down (the library's aim poses), with
  the reload clip and a throwing swing over them.
- Ground: patches of short dry grass on the open ground, mixed with straw-coloured ones, so the
  sand isn't the same everywhere. Not on beaches, rock or steep slopes.
- HUD: an icon for every weapon, ammo under it as total-clip (`68-17`) for guns and a count for
  throwables, as in San Andreas, and a crosshair whose four arcs open with the spread and turn
  red over a living person.
- Dev menu → Cheats: all weapons with ammo, drop all weapons, infinite ammo.

### Changed
- WASTED loses every weapon as well as $100.

### Polish ✨
- Fire and smoke fade softly where they meet the ground and glow through the dust haze.

## [0.15.3] - 2026-12-07

### Added
- 3-hit fist combo, as in San Andreas: LMB three times in a row is jab, cross, then a slower
  hook with a longer step in (20 damage) that knocks people down. Wait more than 0.6 s between
  punches and it starts over at the jab.

### Changed
- Wall textures start at the bottom-left corner of every wall: a whole row of squares sits on
  the lowest ground in front of each wall (on slopes, the low end) and every wall starts with a
  whole column at its left end, instead of running on round the corner from the last wall and
  down from the roof line. The plinth band follows the wall's own ground.
- Where a sidewalk runs along a plaza, the sidewalk is cobbled and the plaza keeps the
  calçada, so two calçada patterns never sit side by side.
- Where two roads run close together (side by side, or meeting at a narrow angle) the strip of
  ground between them is paved: each road's sidewalk reaches half way across, in cobbles, so
  no bare sand is left between them and no two calçada patterns meet. Roads without
  sidewalks pave such a strip too (up to 2.4 m).
- A punched pedestrian staggers on the spot (long enough for the rest of a combo) and runs off
  once the hits stop, instead of running after the first jab; a jab or cross knocks them down
  less often (8%, was 25%).

### Fixed
- Pieces of sidewalk were missing opposite T-junctions: the round end of the side road just
  reached the far edge of the main road and counted as a junction there; only a real overlap
  (over 30 cm) does now.
- Sidewalks between two close roads were dropped whole, leaving strips and wedges of bare sand.

## [0.15.2] - 2026-12-07

### Added
- Four more calçada portuguesa patterns next to the classic wave: diagonal bands, black
  diamonds (xadrez), rings with a dot (flores) and a lattice (malha). Each busy side street
  gets one, by its name, so a street keeps its pattern end to end.
- `tests/capture_v15b.gd`: wall close-up, every calçada pattern, the Dynamo, fish in the
  ocean, the museum's 3D map model.

### Changed
- Blockout textures at the reference scale: 25 cm squares (four "256" squares to the metre),
  thick dark lines between squares and thicker ones every metre with solid blocks where they
  cross, and the "256" in blocky pixel digits in the top-left and bottom-right corner of every
  square. Walls 3 m per tile (12 x 12 squares) with a 1 m x 1.25 m window; dev floors 2 m (8 x
  8, heavy line every metre); crates 1 m.
- The Nakato Dynamo is always red.

### Fixed
- Side streets never got calçada (every one was cobbled): the street's building density was
  not loaded from the map data, so the "busy street" test always failed.
- After a teleport or respawn the corner text kept the old street and neighbourhood for a
  while: a jump of more than 40 m now shows the new place at once (and drops the old street).

## [0.15.1] - 2026-12-07

### Changed
- The texture pack looks much more like the level-blockout reference: stronger colours (teal,
  mint, orange, terracotta, lavender...), a soft vertical gradient, a fine sub-grid with dots at
  the crossings, a thick dark tile edge with a solid square at every corner and mid-edge, a
  slanted size label, a framed window; the plinth bands are the lighter/darker tone of the wall
  (mint under teal).
- The gym, zoo and museum floors are orange blockout tiles (2 m, with 1 m lines, so the gym
  stays measurable) instead of the grey grid; port crates use a blockout crate texture.

## [0.15.0] - 2026-12-07

### Added
- Own texture pack (`tools/make_textures.py`, generated, no third-party pixels) in the
  prototype-grid style: thick dark grid lines with cross marks, a sub-grid, a size label and a
  window per storey, in ten wall palettes. A house's palette comes from its height (warm earth
  colours for low houses, cooler ones for tall ones) and its neighbourhood, and every wall has a
  plinth band along the bottom in a shade of its colour. Grid roofs too.
- Roads are asphalt (aggregate, wear patches, fine cracks). Sidewalks are calçada portuguesa
  (white limestone and black basalt setts in the wave pattern) on the main and busy streets,
  basalt cobbles on the others; plazas are calçada.
- Teleport pads now need F: standing on one shows a GTA-style help box ("Press F to teleport to
  the ZOO"). Each destination has its colour (gym orange, zoo green, museum purple, town blue)
  on the pad, a light column and the sign. If something stands on the landing spot (a car, a
  crate) you land on the nearest clear ground instead. The town has its own row of pads by the
  bridge.
- Morro Curral: a windowless cube building with a big radar dish turning on its roof (railing,
  turntable, yellow ladder up the back), a radome, a weather mast with anemometer and wind vane,
  and a log-periodic antenna.
- Ilhéu da Palmeira: a low sandbank with no bridge (swim or ride over) with palms, a striped
  lawn chair under a beach parasol, a towel, coconuts, and a little table with a cocktail on it
  (glass, straw, paper umbrella, a slice of lime).
- Two more suspension bridges, from the ring road straight to the gym and museum islets.
- Stadium car park on the triangle of land across from the players' entrance: asphalt, kerb,
  painted bays with wheel stops, lamp posts, a P sign, and a few cars parked nose in.
- Commentary booth glass is see-through and breaks when hit (shards fly); it comes back two
  minutes later, once you are well away.
- More parked vehicles: three of each car in town, and pickups, wagons, quads and bikes left out
  in the barren lands far from any road (24 + 2 at the gym, was 12).
- Zoo: every vehicle model on a plinth, the new antennas (with the turning radar dish), a swatch
  of every texture in the pack, the lawn chair and cocktail, a pane of breakable glass, a ladder.
- Museum: "wall colours" diorama (the palette groups on little houses of one, two and three
  storeys), a toy minibus going round a little ring road with how traffic works, a glass pane.
- Gym: two vehicle kicker ramps (1 m and 2 m) with a long run-up, and a quad and a pickup parked
  at the start.
- `tests/test_world15.gd`, `tests/capture_v15.gd`.

### Changed
- The hill is called Morro Curral (as locally, and as its street, Rua Morro Curral) instead of
  OSM's "Monte Curral", everywhere: zone name, map, district, dev menu.
- The islets are about 25% bigger, farther apart (gym and museum about 850 m apart), with
  more irregular shores (more harmonics plus a cove cut into each).
- The Avenida Marginal winds more: rounder corners, more and bigger bends plus a random
  wander, and no more straight runs where it met the map limits (soft limit instead of a clip).
- Ladders are safety-yellow painted steel with galvanised rungs and wall brackets, so they
  stand out from any wall.
- The baked world scene (`scenes/world/espargos.scn`, ~60 MB) is no longer in git: rebuild it
  after cloning with `godot --headless --script res://tools/bake_world.gd`.

### Fixed
- Climbing onto the aquarium dropped you inside it with no way out: the tank has a glass lid.
- The stone wall along the track up Morro Curral cut across another road: it was only checked
  at its corner points, now every metre, with room for its thickness.
- Labels on the dev islets cast shadows of their text on the ground.
- Wild plants grew on the teleport pads, trees in the car park.

### Polish ✨
- The "$00" after the money is smaller, on the same baseline, as in the GTA money display.
- The booth's "RÁDIO MORABEZA" sign sits on the roof edge instead of over the window.

## [0.14.0] - 2026-12-07

### Added
- Traffic: about 8 NPC cars drive the road network around the player. They keep right, slow
  for bends and for the turn into the next road, and stop behind the player or anything else
  in their lane (with a honk). After waiting, they go round it in the other lane. They spawn
  out of sight and are cleared once far behind.
- Pedestrians: people in everyday clothes (skin tones, shirts, trousers, shoes; never the
  player's look) walk the sidewalks. A spectator crowd sits in the stadium stand, and people
  stand and chat on the port quay.
- Run over: a vehicle at walking pace only shoves people aside. Above 4 m/s it hurts (player
  and pedestrians), and above 6.5 m/s it knocks them down as a ragdoll. Hurt pedestrians get
  up and run; dead ones stay down. Punches and kicks hurt pedestrians too.
- Carjacking: F at an NPC's car (under 7 m/s) makes it stop. The player opens the door,
  punches, pulls the driver out onto the road and drives off.
- Passenger side: F picks the nearer door. From the right the player gets in on the
  passenger seat and slides across to the wheel. The Dynamo, Hilo and Duna Cruiser have
  right doors now; the Aluguer uses its sliding door.
- Tyre smoke from wheelspin on hard launches, sideways skids and locked brakes.
- Sparks where the bodywork scrapes along a wall or another car.
- Dev menu → Layers: traffic on/off, number of cars and pedestrians.
- Test: `test_traffic`. Screenshots: `capture_v14`.

## [0.13.0] - 2026-12-07

### Added
- Ragdoll (11 capsule bodies with cone and hinge joints): a fall from about 6 m or more drops
  the player in a heap, bailing out of a vehicle above 9 m/s throws them out limp, and death
  on land crumples the body. Once it stops, the player turns the right way, crouches out of
  the ragdoll pose and stands up.
- High dive: falling from more than 3 m towards deep water, the body tips head first, arms
  straight with the hands together, legs together, and goes in under the surface.
- Coloured skin: every body part in its own colour (red, blue, green, yellow, orange, purple)
  with grey joints. Dev menu → Player → Skin; remembered between runs.
- Stairs: steps up to 36 cm are walked up one at a time. The body steps up and the model eases
  after it, so each step reads. The gym has a stairs exhibit (18, 27, 36 and 45 cm risers).
- From the water: Space jumps up and grabs ledges up to about 1.9 m above the surface (the
  quay, jetty decks) and hangs from them; low edges (a boat's side) are pulled out onto
  straight away.

### Changed
- Vault: a speed vault instead of the spin. Both hands go down on the wall top, the body
  tips onto them and both legs swing over together to one side.
- Smoother animation: longer crossfades between calm states (0.3 s), short ones into quick
  moves (punches, rolls).
- A normal hard landing recovers sooner (the landing clip plays faster and can be left after
  0.3 s).

### Fixed
- The ground in front of the quay wall ramped up out of the water (the heightmap's 2 m cells
  straddled the edge), so a swimmer could never reach the wall. The ground now drops to the
  port floor under the apron, which has its own collision.
- A high dive kept the body upright: the oxygen update levelled the model every frame out of
  the water.

## [0.12.0] - 2026-12-07

### Added
- Map expansion: a second topographic export (west of the first) merged in. The two exports
  are aligned on the 95 buildings they share (0.03 m residual), duplicate buildings, roads,
  trees and green areas are dropped, and the heightmaps are joined with a height offset.
  The playable town is now about 1.7 × 1.1 km.
- Speedometer while driving: a dial with a needle, big km/h digits and a rev bar, next to
  the minimap. It fades in when getting in.
- Pixeldown as the fallback HUD font when Pricedown is not installed (neither is bundled).
- Gym: the jump-gap row ends with a gap nobody can make (red), and the 1.5 m thin wall is
  marked "climb over".

### Changed
- Ground the export does not cover (the pad around the town and gaps between exports) gets
  rolling relief instead of flat fill, and the coast outline wobbles at more scales, so
  shores and islets read as natural instead of rectangular.
- The summit wall on the mountain is split where it would cross a road.
- Ledges under 2.5 m are climbed straight up (taller ones take longer); ledges up to about
  3.5 m are grabbed and the player hangs first.
- The location text only shows the line that changed (street or neighbourhood), and only
  after the new name has held for a second.
- The player spawns in the middle of a street with sidewalks, away from junctions.

### Fixed
- The dev menu's HUD toggle no longer leaves "WASTED" on screen.
- Getting out of a sunk car (or bailing into the sea) no longer shoots the player to the
  surface; they swim from where they are.
- The port slipway has collision, and boats (anchored and in the yard) have hulls you can
  stand on. Yard boats no longer overlap the shipyard shed.
- The stadium running track no longer cuts into the pitch corners, and bushes no longer
  grow through the stadium wall.
- The camera no longer goes inside the car you are driving or under the ground.
- Museum: the town model grew with the map and ran into the exhibits; it now scales down to
  fit the room (and says its scale on the label).
- The quay test expected an invisible wall that went away with swimming (0.5.0): it now
  checks that running off the quay lands you in the sea, swimming.
- Nakato Hilo: the bed sides were missing (the rear wheel arch poked above the bed line, so the
  side profile did not triangulate and was dropped). The vehicle bake now warns about any
  profile that does not triangulate.

### Polish ✨
- Vehicles coast to a stop off the throttle (rolling resistance and engine braking), hold still
  on slopes up to about 20° when stopped, brake much harder on the handbrake, feel heavier, and
  slide over bumps instead of snagging. Wheel rays start higher and each wheel has a bump stop,
  so hard landings no longer sink the wheels into the ground.
- Vehicle glass is darker, and body materials are double-sided.
- Money counts like an odometer: digits roll over one by one, leading zeros are dimmed.
- Kick: a real wind-up. Weight sits back on a bent standing knee, the kicking knee comes up
  with the shin folded under it, then snaps out.
- On the Brutus Monstro and the Ventania 450 each hand grips its own end of the handlebars
  (two-bone arm IK, elbows out), leaning forward to reach, instead of both hands meeting in
  the middle.
- Museum: the town model's sea and the boat tank are rippling, glinting, see-through water,
  and the model table has a rim.

## [0.11.1] - 2026-12-07

### Changed
- The HUD font loader finds Pricedown under the name Typodermic ships it
  (`assets/fonts/Pricedown Bl.otf`), so the file can be dropped in without renaming.
- `assets/fonts/*.otf`, `*.ttf` and their `.import` files are git-ignored.

### Fixed
- CREDITS, README and the 0.10.0 notes called Pricedown "free for commercial use". The
  current Typodermic Desktop EULA (v260817) only covers static work: it forbids
  redistributing the font and embedding it in games, so it stays out of the repo and a
  shipped build needs a separate licence.

## [0.11.0] - 2026-12-07

### Added
- Vehicles (GTA-style, fictional names for what you see on Sal), two of each parked around
  town at fixed spots (random but seeded) with fixed colours:
  - **Nakato Dynamo**: Toyota Dyna-like cab-over flatbed truck, slow and heavy, bogs down off-road
  - **Nakato Aluguer**: HiAce-like minibus, Sal's shared taxi, with a sliding side door and
    luggage on the roof rack; one is always parked near where you start
  - **Nakato Hilo**: Hilux-like double-cab pickup, good off-road
  - **Duna Cruiser**: Land Cruiser 70-like wagon with snorkel, roof rack and spare wheel,
    the best car off-road
  - **Brutus Monstro**: monster quad, no doors, agile on sand and rock
  - **Ventania 450 EXC**: KTM-like orange enduro bike, fastest off-road, leans into turns
- Models are procedural (`scripts/vehicles/vehicle_model.gd`, baked by
  `tools/bake_vehicles.gd` to `scenes/vehicles/*.scn`): extruded side profiles with real wheel
  arches, glass you can see the driver through, pillars, grille, lights, bumpers, mirrors on
  the doors, interior with seats, dashboard and steering wheel, and the model name in dark
  chrome on the lower rear (on the side panels of the bike and quad), GTA-style.
- Driving (`scripts/vehicles/vehicle.gd`): raycast wheels with spring and damper suspension
  and anti-roll, tyre grip limited by load (friction circle), engine force fading to the top
  speed, brakes, reverse, handbrake slides (Space), steering that narrows with speed, a little
  air control, downforce. Off the paved roads every model has its own grip and drag, so the
  Hilo, Duna Cruiser, quad and bike keep going on sand where the Aluguer and Dynamo crawl.
  Wheels steer, spin and follow the suspension; brake and reversing lights; procedural engine
  sound with gears, and a horn (H).
- Getting in (F near a vehicle), GTA sequence: walk to the driver's door, open it, get in
  (sitting clip, hips pinned to the seat), shut it, the vehicle's name shows in the corner.
  F again: stop, open, get out, shut. Bikes and quads: a quick mount and dismount. Blocked
  door side: out the other side or over the roof.
- Jumping out of a moving vehicle (faster than 18 km/h): the door flies open, you tumble
  along the ground and lose health (4 per m/s above 6 m/s: about 40 at 58 km/h); the empty
  vehicle rolls on.
- Water: once water covers the engine it dies for good (lights out, no throttle); the vehicle
  floats a moment and sinks. Inside a sunk vehicle the O2 bar drains, then health. Getting
  out under water: you swim.
- Chase camera per model (further back and higher for the truck), swings back behind the
  direction of travel when you leave the mouse alone, wider field of view with speed;
  km/h in the stats.
- Moved or drowned vehicles go back to their spot when the player is far from both (GTA).
  Parked vehicles far from the player sleep (no physics cost).
- Museum: the spawn spots as coloured pins on the 1:60 model of Espargos, with a legend.
- Dev menu Cheats: spawn any vehicle in front of you.
- `tests/test_vehicles.gd` (spawns, the whole enter/exit sequence, driving every model,
  bailing out, off-road speeds, drowning in a car) and `tests/capture_v11.gd`.

### Changed
- `LocationInfo` also bakes a paved-ground mask (roads, sidewalks, plazas, pitches) used for
  the vehicles' grip.
- The player collides with vehicles and can climb onto them.

## [0.10.0] - 2026-12-07

### Added
- GTA San Andreas-style HUD in the top-right corner, scaled with the window: weapon icon
  (fists, "Fist" by Lorc from game-icons.net, CC BY 3.0) and name, health and armour bars,
  O2 bar only in the water, money in Cape Verdean escudos (`00017438$00`, counting up and down
  to the real value), and five wanted stars (gold when wanted, flashing after a change). Bars
  flash when hit and health blinks under 25 %.
- Health, armour, money, wanted level (`scripts/player/player_stats.gd`). Armour soaks
  damage first, except drowning and falls. Out of air: 10 health a second. Landing faster
  than 15 m/s (about an 11 m drop) hurts; a landing roll softens it.
- WASTED: hit reaction, the body falls over, the picture drains to grey in slow motion, the
  camera rises over the body and sways side to side, "WASTED" in red, then a fade and you
  wake up outside the hospital with full health, $100 less and no wanted stars.
- Fists: hold RMB for the fighting stance (face the camera, strafe), LMB punches (jab and
  cross in turn), F kicks (procedural leg, `scripts/player/kick_leg.gd`), Space dodges.
  Hits shove physics objects and call `take_hit()` on anything that has it.
- Neighbourhoods (`tools/districts.py`): nine of about the same size (85-114 % of the
  target), bordered by roads wherever there is one, named after the real neighbourhoods of
  Espargos (Preguiça, Bairro Novo I and II, Hortelã de Cima, Chã Matia, Chã de Fraqueza,
  Monte Curral) and other real Sal places (Fontona, Ponta Preta). The location text and the
  stats show them; the big map draws dashed borders and names.
- Fictional street names for every unnamed road (116 streets, Cape Verdean flavour; streets
  passing a landmark take its name) and names for plazas, pitches and pools.
- Stadium (`scripts/world/stadium_builder.gd`): 6-lane running track around the pitch; a
  grandstand along one long side with seats in flag colours, aisles and side stairs; the
  commentary booth ("Rádio Morabeza") on the very top, reached by a ladder up the back; under
  the stand, the players' entrance from outside, a corridor to the tunnel onto the pitch, and
  home and away locker rooms (lockers, benches, tactics board, lights).
- Sea bed relief (`tools/seabed.py`): dunes, rocky ridges and hollows, plus about 700 big
  boulders (3-10 m, with collision).
- Gym, zoo and museum icons on the minimap and the big map.
- Input actions: `lock_on` (RMB), `attack` (LMB), `handbrake` (Space), `horn` (H).
- Dev menu Cheats: money, wanted level, health, armour, hurt, kill, god mode.
- Tests: `test_districts.gd`, `test_stadium.gd`, melee/health/death checks in
  `test_player.gd`; captures `capture_v10.gd`, `capture_stadium.gd`.

### Changed
- Controls are listed one per line on the left (driving controls in a vehicle), and the stats
  one per line on the right, under the HUD: fps, frame time, CPU % of the game process, RAM,
  VRAM, draw calls, triangles, position, speed, state, neighbourhood. They replace the old
  debug line and the dev menu's stats overlay (the dev menu option now adds extra render
  counters).
- Location text (street, neighbourhood) in the HUD font, larger, GTA-style.
- Stadium walls 3 m → 4.5 m, too tall to jump or climb; the entrance by the road is a small
  pedestrian gate under the stadium name. The houses the map data had inside the stadium are
  gone.
- The gym, zoo and museum islets are about 300 m apart (was 180 m), with irregular coastlines:
  stronger shoreline harmonics and a headland or spit on each, plateau edges that follow them.

### Removed
- The breath bar under the crosshair (now the HUD's O2 bar) and the old one-line debug text.

### Notes
- Pricedown (Typodermic, free for commercial use) is not bundled. Put `pricedown.otf` or
  `.ttf` in `assets/fonts/` and the HUD uses it.

## [0.9.1] - 2026-12-07

### Changed
- The haze is now Saharan dust, like Cape Verde's *bruma seca*. The fog is warm beige
  (0.88, 0.79, 0.65) with a little sun scatter, starts at 30 m and thickens sooner (curve
  0.85). The sky is washed milky by the same dust overhead (`dust` 0.45) and much more toward
  the horizon (`haze_height`, `haze_curve`). It has a glow around the sun (`sun_glow`) and a
  dimmer sun disc (`sun_dim`). Sunlight is a little warmer.
- `tests/capture_v09.gd` restores the scene's own fog for the "after" shots instead of
  hard-coded values.

## [0.9.0] - 2026-12-07

### Added
- Dev menu: *Fog start*, *Fog curve* and *Fog thickness* sliders.
- `tests/capture_v09.gd`: four views (over town, Monte Curral, street, from the museum islet),
  shot and timed with the old and the new fog and render distance.

### Changed
- Render distance 1500 m → 520 m, hidden by depth fog. The fog starts at 70 m and is opaque
  just before the far plane, so nothing pops in or out at the edge. The haze makes the town
  feel bigger. Wide views over town: 726 → 423 draw calls, 30 → 26.5 ms. From the islets:
  766 → 236 draw calls, 27 → 23 ms. Street level unchanged.
- The sky has a haze band at the horizon in the fog colour (`haze_height`, `haze_energy` in
  `shaders/sky_panorama.gdshader`), so distant hills fade into the sky instead of into a
  grey wall. Fog and haze are a light blue-grey (0.80, 0.84, 0.88) at energy 1.7.
- The dev menu's *Render distance* (150–2000 m) moves the far plane and the end of the fog
  together. Saved settings use new keys, so old saved fog and distance values are ignored.
- Under water the fog switches back to exponential for the blue murk.

## [0.8.1] - 2026-12-06

### Added
- Sign clearance check at bake time (`DevKit.check_signs`): nothing may reach into an island
  sign (board, posts and a margin) or stand in the 3 m in front of its face. Checks the
  merged island mesh triangle by triangle and every exhibit node, and prints a `[signs]`
  line per island. `tests/test_signs.gd` checks that it catches planted clashes.

### Removed
- The "you are here" pin on the museum's scale model.

### Fixed
- Museum boards stood behind their exhibits as seen by visitors (the boat, the capsules and
  the fish tank hid them); they now stand beside them. The zoo's MATERIALS board faced into
  its own grid of samples; it now stands at the grid's corner facing the visitors.

## [0.8.0] - 2026-12-06

### Added
- Museum scale model: the whole map at 1:60 on a table (terrain with 2x relief, every
  building, roads, the sea and the islets).
- `tests/capture_v08.gd`: screenshots of the scale model and the island captions.

### Removed
- The museum's text boards: converter docstrings, builder header comments, the sea shader's
  wave table and the changelog wall.

### Changed
- Island boards carry a 3D title and a one-line 3D caption instead of paragraphs, on the gym,
  zoo and museum. Long labels shortened ("AQUARIUM", "fishing boats", "port props").

## [0.7.0] - 2026-12-04

### Added
- Big map on M (`scripts/ui/big_map.gd`), like the San Andreas pause map. It shows the whole
  island north-up with the same radar colours, the player arrow, the blips, district and
  islet names, a scale bar and a north marker. Zoom with the mouse wheel or +/-, pan by
  dragging or with WASD/arrows, C centres on the player, M or Esc closes it. The game pauses
  while it is open.
- `tests/capture_v07.gd`: screenshots of the big map and the island text.

### Changed
- Text on the gym, zoo and museum islets is extruded 3D lettering (`DevKit.text3d`, a
  TextMesh) with depth, shading and shadows, instead of flat labels. White labels became dark
  letters, which read better on the light floor and the coloured blocks. Long board text is
  still printed flat on the boards.

### Fixed
- Board text ran into the posts in front of the boards and looked cut off. The body text is
  now measured with the real font and shrunk until it fits between the posts, and long titles
  shrink too.

## [0.6.0] - 2026-12-04

### Added
- Dev menu on Tab (`scripts/ui/dev_menu.gd`), hidden by default:
  - **Graphics**: sun light, shadows, shadow distance, splits and map size, sun and ambient
    energy, glow, fog and fog density, render distance, a detail-distance multiplier for every
    visibility range, mesh LOD bias, render scale with bilinear or FSR 1 upscaling, MSAA,
    FXAA, anisotropic filtering, occlusion culling, vsync, an fps cap, and debug draw modes
    (unshaded, lighting only, overdraw, wireframe). Saved to `user://dev_menu.cfg`.
  - **Layers**: show or hide each part of the world, roof details, labels, the player, the
    HUD and minimap rendering, to see what each costs.
  - **Player**: speeds, acceleration, jump height, gravity, shimmy and swim speed, field of
    view, mouse sensitivity.
  - **Cheats**: teleport to town, the gym, zoo and museum islets, the summit, the port, the
    bridge or under water; noclip flying; infinite air; time scale.
  - **Stats**: fps, frame, process and physics time, draw calls, objects, triangles, video
    memory, with an optional on-screen overlay.
- The ledge shimmy is animated hand over hand: the lead hand lets go and reaches out, the
  body follows, then the trailing hand catches up. The legs dangle and sway, and the body
  pulls up and leans with each step. Movement goes in steps instead of sliding.
- `tests/bench.gd` prints draw calls, objects and triangles, and measures render scale,
  shadow splits, sea, sea life, glow and fog on their own.
- `tests/capture_v06.gd`: screenshots of the shimmy, the minimap and the dev menu.

### Changed
- Faster running: jog 7 m/s (was 5.6), sprint 11.5 m/s (was 9). Walk, jog and sprint each map
  onto their own animation clip, played faster to match, so the jog no longer turns into a
  sprint animation. The sprint jump clears 7.8 m and the jog jump 4.7 m; the gym is
  re-measured.
- Minimap in the style of the GTA San Andreas radar: olive-grey land, pale grey roads,
  blue-grey water, dark blocks for buildings, dull green parks, a thick black rim and a white
  player arrow with a black outline. Landmarks are no longer coloured; their blips mark them.
- Textures are imported with mipmaps and VRAM compression. They were uncompressed and had no
  mipmaps, so distant walls and roads read full 1024² textures. Frame time at 1600×900 on an
  Intel UHD 630: 30.9 → about 23 ms (33 → 44 fps). Buildings went from 7.5 to 1.9 ms.

### Fixed
- The town had no land on the minimap. The coast outline crosses itself at a few cliffs, so
  it couldn't be triangulated; it is cleaned up first now (it only showed once the background
  became the sea colour).

## [0.5.1] - 2026-12-04

### Fixed
- Hanging from a ledge, climbing up and ladders: the hands are at shoulder width instead of
  crossing over each other. The sideways axis in `scripts/player/arm_reach.gd` pointed the
  wrong way, so each arm tilted towards the other.

## [0.5.0] - 2026-12-04

### Added
- Player moves: crouch (C / Ctrl, toggle), roll (Q, or crouch while running; also on hard
  landings at speed), spinning vault over walls up to 1.4 m, climbing onto ledges up to
  1.4 m, ledge grab in the air with shimmy, climbing up and kicking off, ladders, swimming on
  the surface and diving with 30 s of air (breath bar, blue underwater fog and tint).
  `scripts/player/arm_reach.gd` raises the arms for hanging and ladders.
- Swaying algae, sea grass, rocks with weed, small corals, starfish and about 90 schools of
  fish around the coasts (`scripts/world/underwater_builder.gd`). The fish swim on the GPU
  (`shaders/fish.gdshader`, `shaders/sway.gdshader`). The sea bed has sand ripples and weedy
  patches.
- Alley walls: 327 gaps under 4.5 m between houses are closed where they open onto a street,
  so the player can't get behind a row of houses. The walls are 3.7 m high, too high to vault
  or grab, and some have a metal door (`tools/town.py`, `scripts/world/wall_builder.gd`).
- Varied house heights, closer to the real Espargos: 256 one-storey, 377 two-storey, 123
  three-storey and 30 four-storey houses, taller towards the centre. Storey heights and
  parapets vary; 83 houses have a recessed top floor. There are 466 roof details: water tanks,
  stair huts and rebar of unfinished floors.
- 40 ladders up to the roofs of low houses.
- Antenna farm on top of Monte Curral (`scripts/world/antenna_builder.gd`): lattice towers,
  monopoles with sector panels and microwave dishes, a 42 m guyed mast, ground dishes,
  an equipment shelter, and yagi, dish and whip antennas on the roofs up there.
- A low stone wall along the downhill side of the track up Monte Curral.
- Three islets south of town (`tools/islands.py`), joined to the ring road by a 254 m
  suspension bridge (Ponte Suspensa) and to each other by footbridges
  (`scripts/world/bridge_builder.gd`). They hold development spaces that are generated from the
  game, after "gyms, zoos and museums" (`scripts/world/devspaces/`):
  - **Gym**: 25 measured, colour-coded test cases (jump gaps, ledges, vaults, slopes, crouch
    tunnels, ladders, shimmy wall, sea depth posts). The numbers come from the Player script.
  - **Zoo**: every vegetation variant, all 46 animations, all 111 materials, houses of 1 to 5
    storeys, walls, boats, props and antennas, an aquarium and lighting booths.
  - **Museum**: boards generated from the code's documentation and CHANGELOG.md, and live
    exhibits (player body rules, boat bobbing, GPU fish, alley-wall rule, culling).
  - Teleport pads between the islands and town.
- More vegetation variety: Prosopis and tamarisk trees beside the acacias, three crown tints,
  Calotropis, succulent clumps (also on beaches), euphorbias, dead bushes, a greener grass,
  dark basalt rocks and rock clusters.
- Culling: occlusion culling is on, with an occluder per chunk of houses. Short visibility
  ranges on small things. Flat terrain chunks are two triangles. Zoo characters animate only
  when the camera is near.
- `tests/test_gym.gd` (automated run through the gym, plus roll, swim and dive) and
  `tests/capture_v05.gd`.
- Minimap shows the islets, bridges and alley walls.

### Changed
- Faster running: jog 5.6 m/s (was 4.5), sprint 9 m/s (was 7.5), walk 2 m/s. Snappier
  acceleration. Above the clips' own speed, the run animation plays faster so the feet don't
  slide. The jump is a bit higher (1.2 m).
- The sea is two-sided (seen from below when diving) and a little more transparent.
- The heightmap is 585 × 754 (it grew south for the islets).
- `tests/test_coast.gd` checks that walking into the sea ends in swimming.

### Removed
- The invisible wall a few metres into the water: the player swims now. The map edge still
  stops them.

## [0.4.0] - 2026-12-03

### Added
- Large footprints are split into separate buildings (`tools/sections.py`). Footprints over
  350 m² are cut along the real building outlines from Google Open Buildings (satellite
  footprints; `tools/fetch_open_buildings.py`, `data/openbuildings/`), and blocks it doesn't
  split are cut across their long side. 143 blocks were split; for example, the police compound
  is now its real separate buildings instead of one 4700 m² box. Sections have varied heights
  (1 to 3 floors).
- Monte Curral is rugged volcanic rock (`tools/mountain.py`): gullies, crags and broken bands of
  rock cliffs too steep to walk up, with scree ledges between them. Walking straight up the
  sides is blocked from 7 of 8 directions; the road to the radio mast is still the easy way up.
- Rock colours on the mountain: dark basalt, rusty scoria and grey strata on the cliffs, and
  grey and red-brown volcanic gravel instead of sand and dirt on the ground.
- `tests/test_mountain.gd`.

### Changed
- The whole block of a church, police station, hospital, school, market or civic building takes
  that building's look. The tower, signs and feature go on its biggest section.
- Steep slopes elsewhere use the same rock colours.
- 813 buildings in the map (from 456): the same blocks, now in sections.

### Fixed
- Police station, Adventist church and other large buildings looked like a single huge box.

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
