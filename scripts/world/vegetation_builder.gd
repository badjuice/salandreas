class_name VegetationBuilder
extends RefCounted
## Trees at the positions marked on the map (with trunk collision) and wild vegetation
## scattered where there are few houses. Species after Sal's dry flora: umbrella acacias,
## multi-trunk Prosopis, feathery tamarisks; shrubs, Calotropis (big pale leaves), succulent
## clumps (also on the beaches), candelabra euphorbias, dead twiggy bushes, two kinds of dry
## grass and three kinds of rock. Each kind has a few mesh variants and colour variants.
## `catalog()` lists every mesh (the zoo islet shows them all).

const CHUNK := 96.0
const WILD_STEP := 3.0             # jittered grid spacing for wild vegetation
## Wild plants are grouped coarser than the town's: each group is a node (about 7 KB with its
## multimesh whatever it holds) and 96 m squares made 57,000 of them on the 11 x 7 km map. The
## visibility range counts from a group's centre, so it grows by the extra half-diagonal and
## nothing near the camera goes missing that showed before.
const WILD_CHUNK := 192.0
const WILD_RANGE_EXTRA := (WILD_CHUNK - CHUNK) * 0.7071
const WILD_DENSITY_RADIUS := 40.0  # look for houses within this radius...
const WILD_MAX_BUILDINGS := 2      # ...and only grow wild stuff if at most this many
const SEED := 20261203

# per wild type: [probability per grid point on scrub ground, visibility range]
const WILD_TYPES := {
	"shrub": [0.06, 300.0],
	"calotropis": [0.015, 260.0],
	"succulent": [0.02, 160.0],
	"euphorbia": [0.004, 260.0],
	"deadbush": [0.02, 200.0],
	"grass": [0.15, 160.0],
	"rock": [0.03, 200.0],
}
## Probability per grid point (WILD_STEP² = 9 m²) by ground cover, after OpenStreetMap's land
## cover (landcover_a/b.png) and what Sal looks like: most of the island is bare stony plain
## (achada) with a low bush every 20-30 m, stones everywhere, dry grass only in tufts; scrub
## and groves (mapped) are greener; sand carries Zygophyllum clumps and grass; salt pans and
## wetland nothing. Calotropis is a weed of disturbed ground: more along the roads.
const WILD_COVER := {
	"scrub": {},          # WILD_TYPES as they are
	"open": {"shrub": 0.010, "calotropis": 0.002, "succulent": 0.008, "euphorbia": 0.0006, "deadbush": 0.008,
		"grass": 0.05, "rock": 0.05},
	"verge": {"shrub": 0.014, "calotropis": 0.010, "succulent": 0.008, "euphorbia": 0.0006, "deadbush": 0.010,
		"grass": 0.08, "rock": 0.04},
	"sand": {"shrub": 0.002, "succulent": 0.012, "grass": 0.03, "rock": 0.008},
	"bare_rock": {"shrub": 0.002, "succulent": 0.004, "deadbush": 0.004, "rock": 0.12},
	"shingle": {"succulent": 0.005, "grass": 0.01, "rock": 0.07},
	"quarry": {"rock": 0.04},
	"bare": {},           # salt pans, wetland, pools
}
const VERGE := 12.0      # m from a road: "verge" instead of "open"
const BEACH_TYPES := ["rock", "succulent"]
const TREE_SPECIES := ["acacia", "acacia", "prosopis", "tamarisk"]


## Trees and palms keep this far (m) off the edge of the carriageway.
const ROAD_KEEP_OUT := 0.8


static func build(map: MapData, mats: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "Vegetation"
	_pits.clear()
	root.add_child(_trees(map, mats))
	root.add_child(_wild(map, mats))
	if not map.palms.is_empty():
		root.add_child(_palms(map, mats))
	if not _pits.is_empty() and mats.has("pit_dirt"):
		root.add_child(_tree_pits(mats))
	return root


# --------------------------------------------------------------------- palms --

static func _palms(map: MapData, mats: Dictionary) -> Node3D:
	var node := Node3D.new()
	node.name = "Palms"
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED + 2
	var meshes := []
	for v in PALM_VARIANTS:
		meshes.append(_palm_variant(v, mats))
	var groups := {}
	var body := StaticBody3D.new()
	body.name = "PalmCollision"
	body.set_meta("no_sparks", true)      # wood: a car hitting a trunk does not spark
	body.collision_layer = 1
	body.collision_mask = 0
	# coconut palms grow in clumps: one or two more beside each beach palm
	var spots := []         # [position, variant, on a sidewalk]
	for k in map.palms.size():
		var p: Vector3 = map.palms[k]
		spots.append([p, rng.randi() % 3, false])
		for c in rng.randi_range(1, 2):
			var a := rng.randf() * TAU
			var q := p + Vector3(cos(a), 0, sin(a)) * rng.randf_range(2.5, 4.5)
			q.y = map.height_at(q.x, q.z)
			if q.y > map.sea_level + 0.6:
				spots.append([q, rng.randi() % 3, false])
	var street := _street_palms(map, rng)
	spots.append_array(street)
	print("[bake] palms: %d on the beaches, %d along the main streets" % [spots.size() - street.size(), street.size()])
	for k in spots.size():
		var p: Vector3 = spots[k][0]
		var on_sidewalk: bool = spots[k][2]
		if map.near_bridge(Vector2(p.x, p.z), 2.5):
			continue
		if CommTowerBuilder.in_compound(map, Vector2(p.x, p.z), 2.0):
			continue
		if not on_sidewalk and map.road_clearance(Vector2(p.x, p.z), false) < ROAD_KEEP_OUT:
			continue
		p.y = (p.y if on_sidewalk else map.height_at(p.x, p.z) - 0.15)
		var v: int = spots[k][1]
		var s := rng.randf_range(0.85, 1.15)
		var xf := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s, s)), p)
		var gk := Vector3i(v, floori(p.x / CHUNK), floori(p.z / CHUNK))
		if not groups.has(gk):
			groups[gk] = []
		groups[gk].append(xf)
		var cs := CollisionShape3D.new()
		var shape := CylinderShape3D.new()
		shape.radius = 0.2 * s
		shape.height = 3.0
		cs.shape = shape
		cs.position = p + Vector3.UP * 1.5
		body.add_child(cs)
	for gk in groups:
		node.add_child(_multimesh("Palms_%d_%d_%d" % [gk.x, gk.y, gk.z], meshes[gk.x], groups[gk], 700.0, true))
	node.add_child(body)
	return node


## Coconut palm: slightly curved, leaning trunk (rings of tapered cylinders) and a crown of
## drooping fronds (double-sided strips).
static func palm_mesh(height: float, lean: float, mats: Dictionary) -> ArrayMesh:
	var parts := {}
	const SEGS := 6
	var top := Vector3.ZERO
	var prev := Vector3.ZERO
	for i in SEGS:
		var t := float(i + 1) / SEGS
		var p := Vector3(lean * t * t, height * t, 0)
		var cyl := CylinderMesh.new()
		var seg_len := prev.distance_to(p)
		cyl.height = seg_len + 0.08
		cyl.bottom_radius = lerpf(0.24, 0.15, float(i) / SEGS)
		cyl.top_radius = lerpf(0.24, 0.15, t) * 0.92
		cyl.radial_segments = 7
		cyl.rings = 1
		cyl.cap_top = false
		cyl.cap_bottom = false
		var dir := (p - prev).normalized()
		var basis := Basis(Vector3.UP.cross(dir).normalized(), Vector3.UP.angle_to(dir)) if dir.cross(Vector3.UP).length() > 1e-4 else Basis()
		_add_prim(parts, cyl, Transform3D(basis, (prev + p) * 0.5), mats.palm_trunk)
		prev = p
		top = p
	# coconuts
	var nut := SphereMesh.new()
	nut.radius = 0.16
	nut.height = 0.32
	nut.radial_segments = 6
	nut.rings = 3
	for k in 3:
		var a := TAU * k / 3.0
		_add_prim(parts, nut, Transform3D(Basis(), top + Vector3(cos(a) * 0.2, -0.25, sin(a) * 0.2)), mats.palm_trunk)
	# fronds
	var fr: Dictionary = {}
	const FRONDS := 9
	for k in FRONDS:
		var a := TAU * k / FRONDS + 0.3 * sin(k * 2.3)
		var d := Vector3(cos(a), 0, sin(a))
		var side := Vector3(-d.z, 0, d.x)
		var length := 3.2 + 0.5 * sin(k * 1.7)
		var rise := 0.5 + 0.2 * cos(k * 3.1)
		var pts := []
		for j in 6:
			var t := j / 5.0
			# arches up, then droops
			pts.append(top + d * length * t + Vector3.UP * (rise * sin(t * PI * 0.8) - 1.6 * t * t))
		for j in 5:
			var t0 := j / 5.0
			var t1 := (j + 1) / 5.0
			var w0 := 0.55 * sin(maxf(t0, 0.08) * PI) + 0.05
			var w1 := 0.55 * sin(t1 * PI) + 0.05
			var a0: Vector3 = pts[j]
			var a1: Vector3 = pts[j + 1]
			var n := (a1 - a0).cross(side).normalized()
			if n.y < 0.0:
				n = -n
			# slight V shape across the frond
			var dip := Vector3.DOWN * 0.12
			_frond_quad(fr, a0 - side * w0 + dip * w0, a1 - side * w1 + dip * w1, a1, a0, n)
			_frond_quad(fr, a0, a1, a1 + side * w1 + dip * w1, a0 + side * w0 + dip * w0, n)
	parts[mats.palm_frond] = fr
	return _finish(parts)


static func _frond_quad(part: Dictionary, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3) -> void:
	if part.is_empty():
		part.merge({"v": PackedVector3Array(), "n": PackedVector3Array(), "i": PackedInt32Array()})
	var base: int = part.v.size()
	part.v.append_array([a, b, c, d])
	part.n.append_array([n, n, n, n])
	part.i.append_array([base, base + 1, base + 2, base, base + 2, base + 3])


# --------------------------------------------------------------- town palms --

const STREET_PALM_STEP := 16.0      # spacing of the palms along a main street's sidewalk (m)
const STREET_PALM_DENSITY := 10.0   # ...on streets with at least this many buildings per 100 m


## Rows of palms on the outer edge of the sidewalks of the main streets in town (none at
## junctions, in front of doorways or against walls). [position, variant, true].
static func _street_palms(map: MapData, rng: RandomNumberGenerator) -> Array:
	var out := []
	for ri in map.roads.size():
		var road: Dictionary = map.roads[ri]
		if road["class"] != "major" or not road.get("sidewalk", false) \
				or float(road.get("building_density", 0.0)) < STREET_PALM_DENSITY:
			continue
		var pts: PackedVector3Array = road.points
		var off: float = road.width * 0.5 + PIT_FROM_KERB
		var square := absi(hash(int(road.id) * 7919)) % 2 == 0      # one pit shape per street
		var carry := rng.randf() * STREET_PALM_STEP
		for i in pts.size() - 1:
			var a := Vector2(pts[i].x, pts[i].z)
			var b := Vector2(pts[i + 1].x, pts[i + 1].z)
			var seg := a.distance_to(b)
			if seg < 0.01:
				continue
			var t := (b - a) / seg
			var nrm := Vector2(-t.y, t.x)
			var d := carry
			while d < seg:
				for side: float in [-1.0, 1.0]:
					var q := a + t * d + nrm * side * off
					var inner: Vector2 = a + t * d + nrm * side * (float(road.width) * 0.5 + 0.2)
					# the sidewalk is really there (no other road crossing), and no building close
					if map.road_clearance(q, false, int(road.id)) < 2.5 or map.road_clearance(inner, false, int(road.id)) < 1.0:
						continue
					if map.road_clearance(q, false) < 0.4:
						continue
					if _building_near(map, q, 1.6):
						continue
					var h := absi(hash(Vector2i(roundi(q.x * 10), roundi(q.y * 10))))
					var y := map.height_at(q.x, q.y) + RoadBuilder.ROAD_LIFT + RoadBuilder.CURB_HEIGHT
					var yaw := atan2(-t.x, -t.y)
					# now and then a pit without its tree: flowers instead
					var empty := h % 5 == 1
					_pits.append([Vector3(q.x, y, q.y), square, not empty, yaw, PIT_R])
					if not empty:
						out.append([Vector3(q.x, y - 0.05, q.y), 3 + h % 2 if h % 5 != 0 else h % 3, true])
				d += STREET_PALM_STEP
			carry = d - seg
	return out


## Tree pits ("caldeiras") on the sidewalks and central strips: [top centre, square, with a
## tree, yaw, half size]. Filled by _trees and _street_palms, built by _tree_pits.
static var _pits := []
const PIT_R := 0.5                # half the pit's width (m)
const PIT_FROM_KERB := 0.72       # pit centre from the kerb face (sidewalks are 1.6 m)


## A town tree at p standing in the paving: on a sidewalk, or on a narrow strip between two
## carriageways (a central reservation). Records its pit; false if it is not a street tree.
static func _street_tree_pit(map: MapData, p: Vector2, h: int) -> bool:
	var near := map.nearest_road(p)
	if near < 0:
		return false
	var road: Dictionary = map.roads[near]
	var inner := map.road_clearance(p, false)         # to the carriageway edge
	var t := _road_dir(map, near, p)
	var yaw := atan2(-t.x, -t.y)
	var square := absi(hash(near * 7919)) % 2 == 0
	var sw := float(road.get("sidewalk_width", 0.0))
	if sw > 0.0 and inner < sw:
		# on the sidewalk: the pit fits between the kerb and the back of the sidewalk
		var r := minf(PIT_R, minf(inner - 0.08, sw - inner + 0.15))
		if r < 0.3 or _building_near(map, p, r):
			return false
		var y := map.height_at(p.x, p.y) + RoadBuilder.ROAD_LIFT + RoadBuilder.CURB_HEIGHT
		_pits.append([Vector3(p.x, y, p.y), square, true, yaw, r])
		return true
	# central strip: a carriageway close on either side
	if inner < 3.5 and map.road_clearance(p, false, near) < 3.5 and map.buildings_near(p, 8.0).is_empty():
		var r := minf(PIT_R + 0.1, inner - 0.1)
		if r < 0.3:
			return false
		_pits.append([Vector3(p.x, map.height_at(p.x, p.y) + 0.04, p.y), h % 3 != 0, true, yaw, r])
		return true
	return false


## Direction of road `ri` (x, z) at the point nearest p.
static func _road_dir(map: MapData, ri: int, p: Vector2) -> Vector2:
	var pts: PackedVector3Array = map.roads[ri].points
	var best := INF
	var out := Vector2.RIGHT
	for i in pts.size() - 1:
		var a := Vector2(pts[i].x, pts[i].z)
		var b := Vector2(pts[i + 1].x, pts[i + 1].z)
		var q := Geometry2D.get_closest_point_to_segment(p, a, b)
		if q.distance_to(p) < best and a.distance_to(b) > 0.01:
			best = q.distance_to(p)
			out = (b - a).normalized()
	return out


static var _bgrid := {}      # Vector2i (32 m cells) -> buildings overlapping it
static var _bgrid_map: MapData


static func _building_near(map: MapData, q: Vector2, r: float) -> bool:
	if _bgrid_map != map:
		_bgrid_map = map
		_bgrid.clear()
		for bd in map.buildings:
			var c: Vector2 = bd.center
			var rr := float(bd.radius) + 2.0
			for gx in range(floori((c.x - rr) / 32.0), floori((c.x + rr) / 32.0) + 1):
				for gz in range(floori((c.y - rr) / 32.0), floori((c.y + rr) / 32.0) + 1):
					var key := Vector2i(gx, gz)
					if not _bgrid.has(key):
						_bgrid[key] = []
					_bgrid[key].append(bd)
	for bd in _bgrid.get(Vector2i(floori(q.x / 32.0), floori(q.y / 32.0)), []):
		if (bd.center as Vector2).distance_to(q) > float(bd.radius) + r:
			continue
		var fp: PackedVector2Array = bd.footprint
		if Geometry2D.is_point_in_polygon(q, fp):
			return true
		for i in fp.size():
			if Geometry2D.get_closest_point_to_segment(q, fp[i], fp[(i + 1) % fp.size()]).distance_to(q) < r:
				return true
	return false

const PALM_AVENUE := 7.0      # trees this close to a main road (the sidewalk) are palms
const PALM_GARDEN := 0.2      # share of the other town trees (yards, gardens) that are palms
const PALM_VARIANTS := 5      # 0..2 coconut palms, 3..4 date palms


## Which palm (variant index) a town tree at `p` is, or -1 for a broadleaf tree: palms line the
## main roads and fill the squares (as in Espargos), and some stand in yards; out in the
## barren lands the trees stay acacias and prosopis.
static func _town_palm(map: MapData, p: Vector2, h: int) -> int:
	var date := 3 + (h / 7) % 2           # date palms (stout, straight) on the avenues and squares
	var coco := (h / 7) % 3
	if not map.area_at(p, ["plaza"]).is_empty():
		return date if h % 3 != 0 else coco
	var near := map.nearest_road(p)
	if near >= 0:
		var road: Dictionary = map.roads[near]
		var d := map.road_clearance(p, false)
		if road["class"] == "major" and d < PALM_AVENUE:
			return date if h % 4 != 0 else coco
		# in town (a street close by): some garden palms
		if d < 25.0 and float(h % 1000) / 1000.0 < PALM_GARDEN:
			return coco if h % 2 == 0 else date
	return -1


static var _palm_meshes := {}


static func _palm_variant(v: int, mats: Dictionary) -> ArrayMesh:
	if not _palm_meshes.has(v):
		match v:
			0: _palm_meshes[v] = palm_mesh(6.5, 0.9, mats)
			1: _palm_meshes[v] = palm_mesh(8.0, 1.4, mats)
			2: _palm_meshes[v] = palm_mesh(5.0, 0.5, mats)
			3: _palm_meshes[v] = date_palm_mesh(5.5, mats)
			_: _palm_meshes[v] = date_palm_mesh(7.5, mats)
	return _palm_meshes[v]


## Date palm: a straight, stout trunk with the stubs of old leaf bases (a rough, scaly look) and
## a dense round crown of stiff, upright-arching fronds, the oldest hanging down dry.
static func date_palm_mesh(height: float, mats: Dictionary) -> ArrayMesh:
	var parts := {}
	const SEGS := 7
	for i in SEGS:
		var y0 := height * i / SEGS
		var y1 := height * (i + 1) / SEGS
		var cyl := CylinderMesh.new()
		cyl.height = y1 - y0 + 0.02
		# each ring flares a little at its top: the cut-off leaf bases
		cyl.bottom_radius = 0.27 - 0.03 * float(i) / SEGS
		cyl.top_radius = 0.33 - 0.03 * float(i + 1) / SEGS
		cyl.radial_segments = 8
		cyl.rings = 1
		cyl.cap_top = false
		cyl.cap_bottom = false
		_add_prim(parts, cyl, Transform3D(Basis(Vector3.UP, i * 0.4), Vector3(0, (y0 + y1) * 0.5, 0)), mats.palm_trunk)
	var top := Vector3(0, height, 0)
	# a clump of dates under the crown
	var dates := SphereMesh.new()
	dates.radius = 0.22
	dates.height = 0.5
	dates.radial_segments = 6
	dates.rings = 3
	for k in 2:
		var a := PI * k + 0.6
		_add_prim(parts, dates, Transform3D(Basis(), top + Vector3(cos(a) * 0.35, -0.45, sin(a) * 0.35)), mats.palm_trunk)
	var fr: Dictionary = {}
	const FRONDS := 16
	for k in FRONDS:
		var a := TAU * k / FRONDS + 0.25 * sin(k * 2.1)
		var d := Vector3(cos(a), 0, sin(a))
		var side := Vector3(-d.z, 0, d.x)
		var old := k % 4 == 3                     # a ring of old fronds hanging down
		var length := 2.6 + 0.4 * sin(k * 1.3)
		var rise := (-0.2 if old else 1.4 + 0.3 * cos(k * 2.7))
		var droop := (1.8 if old else 0.9)
		var pts := []
		for j in 6:
			var t := j / 5.0
			pts.append(top + Vector3.UP * 0.1 + d * length * t * (0.7 if old else 1.0) + Vector3.UP * (rise * sin(t * PI * 0.6) - droop * t * t))
		for j in 5:
			var t0 := j / 5.0
			var t1 := (j + 1) / 5.0
			# narrow, stiff fronds (date palm leaflets stick out stiffly)
			var w0 := 0.32 * sin(maxf(t0, 0.1) * PI) + 0.03
			var w1 := 0.32 * sin(t1 * PI) + 0.03
			var a0: Vector3 = pts[j]
			var a1: Vector3 = pts[j + 1]
			var n := (a1 - a0).cross(side).normalized()
			if n.y < 0.0:
				n = -n
			var dip := Vector3.DOWN * 0.08
			_frond_quad(fr, a0 - side * w0 + dip * w0, a1 - side * w1 + dip * w1, a1, a0, n)
			_frond_quad(fr, a0, a1, a1 + side * w1 + dip * w1, a0 + side * w0 + dip * w0, n)
	parts[mats.palm_frond] = fr
	return _finish(parts)


# --------------------------------------------------------------------- trees --

static func _trees(map: MapData, mats: Dictionary) -> Node3D:
	var node := Node3D.new()
	node.name = "Trees"
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var meshes := {}       # "trunk|crown" -> ArrayMesh
	var groups := {}       # [key, chunk] -> Array[Transform3D]
	var body := StaticBody3D.new()
	body.name = "TreeCollision"
	body.set_meta("no_sparks", true)
	body.collision_layer = 1
	body.collision_mask = 0
	var walls := _stadium_walls(map)
	var skipped_on_road := 0
	for t in map.trees:
		var p0: Vector3 = t.pos
		# not inside the stadium, and the crown clear of its wall
		if _near_walls(walls, Vector2(p0.x, p0.z), float(t.crown) * 0.6 + 0.5, true):
			continue
		if not map.area_at(Vector2(p0.x, p0.z), ["parking"]).is_empty():
			continue
		if CommTowerBuilder.in_compound(map, Vector2(p0.x, p0.z), float(t.crown) * 0.5):
			continue
		# OSM trees that ended up on a carriageway (roads moved or made up): leave them out;
		# street trees on the sidewalk stay
		if map.road_clearance(Vector2(p0.x, p0.z), false) < ROAD_KEEP_OUT:
			skipped_on_road += 1
			continue
		var h := absi(hash(Vector2i(roundi(p0.x * 10), roundi(p0.z * 10))))
		var species: String = TREE_SPECIES[h % TREE_SPECIES.size()]
		var palm := _town_palm(map, Vector2(p0.x, p0.z), h)
		if palm >= 0:
			species = "palm%d" % palm
		if map.road_clearance(Vector2(p0.x, p0.z), false) < 3.5 and not map.buildings_near(Vector2(p0.x, p0.z), 40.0).is_empty():
			_street_tree_pit(map, Vector2(p0.x, p0.z), h)
		var tint := absi(hash(roundi(p0.x * 7 + p0.z * 13))) % 3
		var key := "%s|%d|%.1f|%d" % [species, int(t.trunk), t.crown, tint]
		if palm >= 0:
			key = species
		if not meshes.has(key):
			meshes[key] = _palm_variant(palm, mats) if palm >= 0 else species_mesh(species, float(t.trunk), float(t.crown), mats, tint)
		var p: Vector3 = t.pos
		p.y = map.height_at(p.x, p.z) - 0.1
		var s := rng.randf_range(0.85, 1.15)
		var xf := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s, s)), p)
		var gk := [key, Vector2i(floori(p.x / CHUNK), floori(p.z / CHUNK))]
		if not groups.has(gk):
			groups[gk] = []
		groups[gk].append(xf)
		var cs := CollisionShape3D.new()
		var shape := CylinderShape3D.new()
		shape.radius = (0.24 if palm >= 0 else 0.22) * s
		shape.height = (3.0 if palm >= 0 else float(t.trunk)) * s
		cs.shape = shape
		cs.position = p + Vector3.UP * shape.height * 0.5
		body.add_child(cs)
	for gk in groups:
		node.add_child(_multimesh("Trees_%s_%d_%d" % [gk[0].replace("|", "_").replace(".", "_"), gk[1].x, gk[1].y],
			meshes[gk[0]], groups[gk], 700.0, true))
	node.add_child(body)
	print("[bake] trees: %d left out on roads" % skipped_on_road)
	return node


static func tree_mesh(trunk_h: float, crown: float, mats: Dictionary, crown_mat: Material = null) -> ArrayMesh:
	var parts := {}
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.12
	cyl.bottom_radius = 0.2
	cyl.height = trunk_h + 0.3
	cyl.radial_segments = 6
	cyl.rings = 1
	_add_prim(parts, cyl, Transform3D(Basis(), Vector3(0, cyl.height * 0.5, 0)), mats.trunk)
	# acacia-like flat umbrella crown, slightly tilted for variety
	var r := crown * 0.6
	var sph := SphereMesh.new()
	sph.radius = 1.0
	sph.height = 2.0
	sph.radial_segments = 9
	sph.rings = 4
	var basis := Basis().scaled(Vector3(r, r * 0.38, r))
	_add_prim(parts, sph, Transform3D(basis, Vector3(0, trunk_h + r * 0.15, 0)), crown_mat if crown_mat else mats.crown)
	return _finish(parts)


# ---------------------------------------------------------------------- wild --

static func _wild(map: MapData, mats: Dictionary) -> Node3D:
	var node := Node3D.new()
	node.name = "Wild"
	var pad_spots := GymBuilder.town_pad_spots(map)
	var meshes := wild_meshes(mats)
	var green := Image.load_from_file(ProjectSettings.globalize_path(map.green_mask_path))
	var cover_a: Image = Image.load_from_file(ProjectSettings.globalize_path(map.landcover_a_path)) if map.landcover_a_path != "" else null
	var cover_b: Image = Image.load_from_file(ProjectSettings.globalize_path(map.landcover_b_path)) if map.landcover_b_path != "" else null
	var coast: Image = null
	if map.coast_mask_path != "":
		coast = Image.load_from_file(ProjectSettings.globalize_path(map.coast_mask_path))
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED + 1
	var stadium_walls := _stadium_walls(map)
	var groups := {}
	var counts := {}
	var z := map.origin.y + 2.0
	while z < map.origin.y + map.size.y - 2.0:
		var x := map.origin.x + 2.0
		while x < map.origin.x + map.size.x - 2.0:
			var p := Vector2(x + rng.randf_range(-1.2, 1.2) * WILD_STEP * 0.5,
				z + rng.randf_range(-1.2, 1.2) * WILD_STEP * 0.5)
			var roll := rng.randf()
			x += WILD_STEP
			var g := 0.0
			if green:
				var px := clampi(roundi((p.x - map.origin.x) / map.step), 0, map.cols - 1)
				var pz := clampi(roundi((p.y - map.origin.y) / map.step), 0, map.rows - 1)
				g = green.get_pixel(px, pz).r
			var cover := "scrub"
			if g < 0.5 and cover_a:
				cover = _cover_at(map, cover_a, cover_b, p)
			var type := _pick(roll, g, "verge" if cover == "open" else cover)
			# the verge table is the denser one: away from the roads, pick again on open ground
			if type != "" and cover == "open" and map.road_clearance(p, true) >= VERGE:
				type = _pick(roll, g, "open")
			if type == "":
				continue
			if map.height_at(p.x, p.y) < map.sea_level + 0.3:   # nothing in the sea
				continue
			if map.in_port(p, 2.0) or map.on_dev_island(p) or map.near_bridge(p, 1.5) or map.on_airport(p, 3.0):
				continue
			var on_pad := false
			for q: Vector3 in pad_spots:
				on_pad = on_pad or Vector2(q.x, q.z).distance_to(p) < 3.0
			if on_pad:
				continue
			if coast and not type in BEACH_TYPES:   # only rocks and succulents on beaches
				var cx := clampi(roundi((p.x - map.origin.x) / map.step), 0, map.cols - 1)
				var cz := clampi(roundi((p.y - map.origin.y) / map.step), 0, map.rows - 1)
				if coast.get_pixel(cx, cz).r > 0.3 and map.height_at(p.x, p.y) < map.sea_level + 4.0:
					continue
			if g < 0.5 and map.buildings_near(p, WILD_DENSITY_RADIUS).size() > WILD_MAX_BUILDINGS:
				continue
			if map.road_clearance(p, true) < 1.2:
				continue
			if map.inside_building(p, 1.5):
				continue
			if not map.area_at(p, ["pitch", "pool", "plaza", "stadium", "parking"]).is_empty():
				continue
			if _near_walls(stadium_walls, p, 2.2, false):     # a big bush would poke through the wall
				continue
			var n := map.normal_at(p.x, p.y)
			if type != "rock" and n.y < 0.85:
				continue
			var v: int = rng.randi() % meshes[type].size()
			var s := rng.randf_range(0.6, 1.4)
			var basis := Basis(Vector3.UP, rng.randf() * TAU)
			if type == "rock":
				basis = basis.rotated(Vector3.RIGHT, rng.randf_range(-0.3, 0.3))
				basis = basis.scaled(Vector3(s, s * rng.randf_range(0.5, 1.0), s * rng.randf_range(0.7, 1.3)))
			else:
				basis = basis.scaled(Vector3(s, s * rng.randf_range(0.8, 1.2), s))
			var pos := Vector3(p.x, map.height_at(p.x, p.y) - 0.05, p.y)
			var gk := [type, v, Vector2i(floori(p.x / WILD_CHUNK), floori(p.y / WILD_CHUNK))]
			if not groups.has(gk):
				groups[gk] = []
			groups[gk].append(Transform3D(basis, pos))
			counts[type] = counts.get(type, 0) + 1
		z += WILD_STEP
	for gk in groups:
		node.add_child(_multimesh("%s%d_%d_%d" % [gk[0], gk[1], gk[2].x, gk[2].y], meshes[gk[0]][gk[1]], groups[gk],
			WILD_TYPES[gk[0]][1] + WILD_RANGE_EXTRA, false))
	print("[bake] wild vegetation: ", counts, " in %d groups" % groups.size())
	return node


## The stadium's outer wall polygons.
static func _stadium_walls(map: MapData) -> Array:
	var out := []
	for a in map.areas:
		if a.kind == "stadium":
			out.append(a.polygon)
	return out


## Within dist of a stadium wall (or, with inside_too, anywhere inside the stadium).
static func _near_walls(walls: Array, p: Vector2, dist: float, inside_too: bool) -> bool:
	for poly: PackedVector2Array in walls:
		if inside_too and Geometry2D.is_point_in_polygon(p, poly):
			return true
		for i in poly.size():
			var a := poly[i]
			var b := poly[(i + 1) % poly.size()]
			if Geometry2D.get_closest_point_to_segment(p, a, b).distance_to(p) < dist:
				return true
	return false


static func _pick(roll: float, green: float, cover := "scrub") -> String:
	if green >= 0.5:
		return "grass" if roll < 0.45 else ("shrub" if roll < 0.5 else "")
	var table: Dictionary = WILD_COVER.get(cover, {})
	var acc := 0.0
	for type in WILD_TYPES:
		acc += float(table.get(type, 0.0)) if cover != "scrub" else float(WILD_TYPES[type][0])
		if roll < acc:
			return type
	return ""


## Ground cover at p (WILD_COVER keys) from the land cover masks (osm_ground.py).
static func _cover_at(map: MapData, a: Image, b: Image, p: Vector2) -> String:
	var px := clampi(roundi((p.x - map.origin.x) / map.step), 0, a.get_width() - 1)
	var pz := clampi(roundi((p.y - map.origin.y) / map.step), 0, a.get_height() - 1)
	var ca := a.get_pixel(px, pz)
	var cb := b.get_pixel(px, pz) if b else Color(0, 0, 0, 0)
	if cb.r > 0.5 or cb.b > 0.5:
		return "bare"
	if ca.a > 0.5:
		return "quarry"
	if ca.g > 0.5 or cb.g > 0.5:
		return "scrub"
	if ca.b > 0.5:
		return "bare_rock"
	if ca.r > 0.5:
		return "sand"
	if cb.a > 0.5:
		return "shingle"
	return "open"           # unmapped stony plain (see VERGE)


static func _shrub_mesh(mats: Dictionary, mat: Material) -> ArrayMesh:
	var parts := {}
	var sph := SphereMesh.new()
	sph.radius = 1.0
	sph.height = 2.0
	sph.radial_segments = 7
	sph.rings = 3
	_add_prim(parts, sph, Transform3D(Basis().scaled(Vector3(0.7, 0.45, 0.6)), Vector3(0, 0.25, 0)), mat)
	_add_prim(parts, sph, Transform3D(Basis().scaled(Vector3(0.45, 0.35, 0.5)), Vector3(0.4, 0.2, 0.25)), mat)
	return _finish(parts)


static func _grass_mesh(mats: Dictionary, mat: Material) -> ArrayMesh:
	var parts := {}
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 0.08
	cone.height = 0.5
	cone.radial_segments = 4
	cone.rings = 1
	cone.cap_bottom = false
	for k in 5:
		var a := TAU * k / 5.0
		var off := Vector3(cos(a), 0, sin(a)) * 0.12
		var tilt := Basis(Vector3(sin(a), 0, -cos(a)), 0.35)
		_add_prim(parts, cone, Transform3D(tilt, off + tilt * Vector3(0, 0.25, 0)), mat)
	return _finish(parts)


static func _rock_mesh(mats: Dictionary, mat: Material) -> ArrayMesh:
	var parts := {}
	var sph := SphereMesh.new()
	sph.radius = 0.4
	sph.height = 0.6
	sph.radial_segments = 6
	sph.rings = 3
	_add_prim(parts, sph, Transform3D(Basis(), Vector3(0, 0.1, 0)), mat)
	return _finish(parts)


# ------------------------------------------------------------ species / variety --

## Every vegetation mesh with a name, for the zoo: [[name, mesh], ...].
static func catalog(mats: Dictionary) -> Array:
	var out := []
	for sp in ["acacia", "prosopis", "tamarisk"]:
		for tint in 3:
			out.append(["tree: %s (%d)" % [sp, tint + 1], species_mesh(sp, 3, 6.0, mats, tint)])
	out.append(["palm 6.5 m", palm_mesh(6.5, 0.9, mats)])
	out.append(["palm 8 m", palm_mesh(8.0, 1.4, mats)])
	out.append(["palm 5 m", palm_mesh(5.0, 0.5, mats)])
	out.append(["date palm 5.5 m", date_palm_mesh(5.5, mats)])
	out.append(["date palm 7.5 m", date_palm_mesh(7.5, mats)])
	var wild := wild_meshes(mats)
	for type in wild:
		for i in wild[type].size():
			out.append(["%s (%d)" % [type, i + 1], wild[type][i]])
	if mats.has("pit_dirt"):
		for sq: bool in [false, true]:
			for tree: bool in [true, false]:
				out.append(["tree pit: %s, %s" % ["square" if sq else "round", "bushes" if tree else "flowers"],
					pit_mesh(sq, tree, 0 if tree else 1, mats)])
	return out


static func wild_meshes(mats: Dictionary) -> Dictionary:
	return {
		"shrub": [_shrub_mesh(mats, mats.shrub), _shrub_mesh(mats, mats.shrub_alt), _shrub_mesh2(mats)],
		"calotropis": [_calotropis_mesh(mats)],
		"succulent": [_succulent_mesh(mats, mats.succulent), _succulent_mesh(mats, mats.succulent_red)],
		"euphorbia": [_euphorbia_mesh(mats, 5), _euphorbia_mesh(mats, 3)],
		"deadbush": [_deadbush_mesh(mats)],
		"grass": [_grass_mesh(mats, mats.grass), _grass_mesh(mats, mats.grass_green)],
		"rock": [_rock_mesh(mats, mats.rock), _rock_mesh(mats, mats.rock_dark), _rock_cluster_mesh(mats)],
	}


static func species_mesh(species: String, trunk_h: float, crown: float, mats: Dictionary, tint: int) -> ArrayMesh:
	var crown_mat: Material = [mats.crown, mats.crown_alt, mats.crown_dry][tint % 3]
	match species:
		"prosopis":
			return _prosopis_mesh(trunk_h, crown, mats, crown_mat)
		"tamarisk":
			return _tamarisk_mesh(trunk_h, crown, mats)
	return tree_mesh(trunk_h, crown, mats, crown_mat)


## Multi-trunk Prosopis: three leaning stems, an irregular crown of several blobs.
static func _prosopis_mesh(trunk_h: float, crown: float, mats: Dictionary, crown_mat: Material) -> ArrayMesh:
	var parts := {}
	var r := crown * 0.5
	for k in 3:
		var a := TAU * k / 3.0 + 0.5
		var lean := Vector3(cos(a), 0, sin(a)) * r * 0.45
		var top := lean + Vector3(0, trunk_h, 0)
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.07
		cyl.bottom_radius = 0.12
		cyl.height = top.length()
		cyl.radial_segments = 5
		cyl.rings = 1
		var dir := top.normalized()
		var basis := Basis(Vector3.UP.cross(dir).normalized(), Vector3.UP.angle_to(dir))
		_add_prim(parts, cyl, Transform3D(basis, top * 0.5), mats.trunk)
		var sph := SphereMesh.new()
		sph.radius = 1.0
		sph.height = 2.0
		sph.radial_segments = 7
		sph.rings = 4
		var rr := r * (0.55 + 0.12 * k)
		_add_prim(parts, sph, Transform3D(Basis().scaled(Vector3(rr, rr * 0.45, rr * 0.9)), top + Vector3(0, rr * 0.1, 0)), crown_mat)
	return _finish(parts)


## Tamarisk: short trunk, tall grey-green feathery cones.
static func _tamarisk_mesh(trunk_h: float, crown: float, mats: Dictionary) -> ArrayMesh:
	var parts := {}
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.1
	cyl.bottom_radius = 0.18
	cyl.height = trunk_h * 0.6
	cyl.radial_segments = 6
	cyl.rings = 1
	_add_prim(parts, cyl, Transform3D(Basis(), Vector3(0, cyl.height * 0.5, 0)), mats.trunk)
	var cone := CylinderMesh.new()
	cone.top_radius = 0.05
	cone.bottom_radius = 1.0
	cone.height = 1.0
	cone.radial_segments = 7
	cone.rings = 2
	var r := crown * 0.35
	for k in 5:
		var a := TAU * k / 5.0
		var o := Vector3(cos(a), 0, sin(a)) * r * (0.5 if k > 0 else 0.0)
		var hh := trunk_h * (1.0 + 0.25 * (k % 2))
		_add_prim(parts, cone, Transform3D(Basis().scaled(Vector3(r * 0.7, hh, r * 0.7)), o + Vector3(0, trunk_h * 0.5 + hh * 0.5, 0)), mats.tamarisk)
	return _finish(parts)


static func _shrub_mesh2(mats: Dictionary) -> ArrayMesh:
	# low, wide, flat-topped bush
	var parts := {}
	var sph := SphereMesh.new()
	sph.radius = 1.0
	sph.height = 2.0
	sph.radial_segments = 8
	sph.rings = 3
	for k in 4:
		var a := TAU * k / 4.0 + 0.3
		_add_prim(parts, sph, Transform3D(Basis().scaled(Vector3(0.55, 0.3, 0.5)), Vector3(cos(a) * 0.45, 0.2, sin(a) * 0.45)), mats.shrub_alt)
	return _finish(parts)


## Calotropis procera: a few upright pale stems with big grey-green leaves.
static func _calotropis_mesh(mats: Dictionary) -> ArrayMesh:
	var parts := {}
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.03
	cyl.bottom_radius = 0.05
	cyl.height = 1.6
	cyl.radial_segments = 4
	cyl.rings = 1
	var leaf := BoxMesh.new()
	leaf.size = Vector3(0.28, 0.02, 0.18)
	for k in 4:
		var a := TAU * k / 4.0 + 0.7
		var o := Vector3(cos(a), 0, sin(a)) * 0.2
		var tilt := Basis(Vector3(sin(a), 0, -cos(a)), 0.15)
		_add_prim(parts, cyl, Transform3D(tilt, o + tilt * Vector3(0, 0.8, 0)), mats.calotropis_stem)
		for j in 4:
			var y := 0.6 + j * 0.28
			var la := a + j * 1.9
			var lp := o + tilt * Vector3(0, y, 0) + Vector3(cos(la), 0, sin(la)) * 0.14
			_add_prim(parts, leaf, Transform3D(Basis(Vector3.UP, la).rotated(Vector3(cos(la), 0, sin(la)), 0.4), lp), mats.calotropis)
	return _finish(parts)


## Succulent clump (Zygophyllum-like): many small fleshy blobs, low to the ground.
static func _succulent_mesh(mats: Dictionary, mat: Material) -> ArrayMesh:
	var parts := {}
	var sph := SphereMesh.new()
	sph.radius = 0.09
	sph.height = 0.16
	sph.radial_segments = 5
	sph.rings = 3
	for k in 14:
		var a := k * 2.4
		var r := 0.05 + 0.03 * k
		_add_prim(parts, sph, Transform3D(Basis(), Vector3(cos(a) * r, 0.05 + 0.02 * (k % 3), sin(a) * r)), mat)
	return _finish(parts)


## Candelabra euphorbia: a cluster of upright ribbed columns.
static func _euphorbia_mesh(mats: Dictionary, arms: int) -> ArrayMesh:
	var parts := {}
	var col := CylinderMesh.new()
	col.top_radius = 0.07
	col.bottom_radius = 0.09
	col.radial_segments = 6
	col.rings = 1
	for k in arms:
		var a := TAU * k / arms
		var r := 0.0 if k == 0 else 0.22
		var h := 1.4 - 0.15 * (k % 3) if k > 0 else 1.7
		col.height = h
		_add_prim(parts, col, Transform3D(Basis(), Vector3(cos(a) * r, h * 0.5, sin(a) * r)), mats.euphorbia)
	return _finish(parts)


## Dead bush: grey twigs fanning out.
static func _deadbush_mesh(mats: Dictionary) -> ArrayMesh:
	var parts := {}
	var twig := CylinderMesh.new()
	twig.top_radius = 0.005
	twig.bottom_radius = 0.025
	twig.height = 0.9
	twig.radial_segments = 3
	twig.rings = 1
	for k in 9:
		var a := TAU * k / 9.0 + k * 0.3
		var tilt := Basis(Vector3(sin(a), 0, -cos(a)), 0.5 + 0.1 * (k % 3))
		_add_prim(parts, twig, Transform3D(tilt, tilt * Vector3(0, 0.45, 0)), mats.deadwood)
	return _finish(parts)


static func _rock_cluster_mesh(mats: Dictionary) -> ArrayMesh:
	var parts := {}
	var sph := SphereMesh.new()
	sph.radius = 0.3
	sph.height = 0.45
	sph.radial_segments = 6
	sph.rings = 3
	for k in 4:
		var a := TAU * k / 4.0
		_add_prim(parts, sph, Transform3D(Basis().scaled(Vector3.ONE * (0.6 + 0.2 * k)), Vector3(cos(a) * 0.35, 0.05, sin(a) * 0.3)), mats.rock_dark if k % 2 else mats.rock)
	return _finish(parts)


# -------------------------------------------------------------------- helpers --

## Append a transformed primitive into `parts` (material -> {v, n, i}); call _finish() after.
static func _add_prim(parts: Dictionary, prim: PrimitiveMesh, xf: Transform3D, mat: Material) -> void:
	var src := prim.get_mesh_arrays()
	var verts: PackedVector3Array = src[Mesh.ARRAY_VERTEX]
	var norms: PackedVector3Array = src[Mesh.ARRAY_NORMAL]
	var idx: PackedInt32Array = src[Mesh.ARRAY_INDEX]
	var nbasis := xf.basis.inverse().transposed()
	if not parts.has(mat):
		parts[mat] = {"v": PackedVector3Array(), "n": PackedVector3Array(), "i": PackedInt32Array()}
	var part: Dictionary = parts[mat]
	var base: int = part.v.size()
	for i in verts.size():
		part.v.append(xf * verts[i])
		part.n.append((nbasis * norms[i]).normalized())
	for k in idx:
		part.i.append(k + base)


static func _finish(parts: Dictionary) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for mat in parts:
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = parts[mat].v
		arr[Mesh.ARRAY_NORMAL] = parts[mat].n
		arr[Mesh.ARRAY_INDEX] = parts[mat].i
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		mesh.surface_set_material(mesh.get_surface_count() - 1, mat)
	return mesh


# ----------------------------------------------------------------- tree pits --

const PIT_VARIANTS := 2           # bush / flower layouts per shape


## The pits as instanced meshes: a stone edge, dark soil and a carpet of little bushes round
## the trunk, or flowers where the pit has no tree. Meshes are made at PIT_R and scaled.
static func _tree_pits(mats: Dictionary) -> Node3D:
	var node := Node3D.new()
	node.name = "TreePits"
	var groups := {}
	var counts := [0, 0]
	for pit: Array in _pits:
		var at: Vector3 = pit[0]
		var tree: bool = pit[2]
		var k := float(pit[4]) / PIT_R
		var v := absi(hash(Vector2i(roundi(at.x * 10), roundi(at.z * 10)))) % PIT_VARIANTS
		var key := [int(pit[1]), tree, v, Vector2i(floori(at.x / CHUNK), floori(at.z / CHUNK))]
		if not groups.has(key):
			groups[key] = []
		groups[key].append(Transform3D(Basis(Vector3.UP, float(pit[3])).scaled(Vector3(k, 1.0, k)), at))
		counts[0 if tree else 1] += 1
	var meshes := {}
	for key: Array in groups:
		var mk := [key[0], key[1], key[2]]
		if not meshes.has(mk):
			meshes[mk] = pit_mesh(key[0] == 1, key[1], key[2], mats)
		node.add_child(_multimesh("Pit_%d_%d_%d_%d_%d" % [key[0], int(key[1]), key[2], key[3].x, key[3].y],
			meshes[mk], groups[key], 220.0, false))
	print("[bake] tree pits: %d with a tree, %d with flowers" % counts)
	return node


## One pit (top of the paving at y = 0): square or round stone edge, soil, and either a ring
## of small bushes leaving the trunk free (tree) or bushes topped with flowers (no tree).
static func pit_mesh(square: bool, tree: bool, variant: int, mats: Dictionary) -> ArrayMesh:
	var parts := {}
	var rng := RandomNumberGenerator.new()
	rng.seed = 7700 + variant * 13 + (1 if square else 0) * 101 + (1 if tree else 0) * 1009
	var r := PIT_R
	var edge := 0.07
	# stone edge: a low kerb round the pit
	if square:
		for side in 4:
			var b := Basis(Vector3.UP, side * PI * 0.5)
			var box := BoxMesh.new()
			box.size = Vector3(r * 2.0 + edge, 0.09, edge)
			_add_prim(parts, box, Transform3D(b, b * Vector3(0, 0.0, r)), mats.curb)
	else:
		var seg := 14
		for i in seg:
			var a0 := TAU * i / seg
			var a1 := TAU * (i + 1) / seg
			var box := BoxMesh.new()
			box.size = Vector3(2.0 * (r + edge * 0.5) * sin(PI / seg) + 0.01, 0.09, edge)
			var am := (a0 + a1) * 0.5
			var b := Basis(Vector3.UP, -am + PI * 0.5)
			_add_prim(parts, box, Transform3D(b, Vector3(cos(am), 0, sin(am)) * r), mats.curb)
	# soil, a little below the edge
	var soil: PrimitiveMesh
	if square:
		var pl := BoxMesh.new()
		pl.size = Vector3(r * 2.0, 0.04, r * 2.0)
		soil = pl
	else:
		var cy := CylinderMesh.new()
		cy.top_radius = r
		cy.bottom_radius = r
		cy.height = 0.04
		cy.radial_segments = 14
		cy.rings = 1
		soil = cy
	_add_prim(parts, soil, Transform3D(Basis(), Vector3(0, -0.005, 0)), mats.pit_dirt)
	# a carpet of small bushes
	var sph := SphereMesh.new()
	sph.radius = 1.0
	sph.height = 2.0
	sph.radial_segments = 6
	sph.rings = 3
	var greens: Array = [mats.pit_green, mats.pit_green_alt]
	var flowers: Array = [mats.flower_red, mats.flower_pink, mats.flower_white] if variant == 0 \
		else [mats.flower_yellow, mats.flower_purple, mats.flower_white]
	var n := 16 if tree else 13
	var placed: Array[Vector2] = []
	var tries := 0
	while placed.size() < n and tries < 400:
		tries += 1
		var q := Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)) * (r - 0.1)
		if not square and q.length() > r - 0.1:
			continue
		if tree and q.length() < 0.2:
			continue            # the trunk
		var ok := true
		for o in placed:
			ok = ok and o.distance_to(q) > 0.13
		if not ok:
			continue
		placed.append(q)
		var size := rng.randf_range(0.07, 0.13)
		var hgt := size * rng.randf_range(0.8, 1.3)
		_add_prim(parts, sph, Transform3D(Basis().scaled(Vector3(size, hgt, size)), Vector3(q.x, 0.02 + hgt * 0.6, q.y)),
			greens[rng.randi() % greens.size()])
		if not tree:
			# blossoms on top of the clump
			for f in rng.randi_range(2, 4):
				var a := rng.randf() * TAU
				var fo := Vector2(cos(a), sin(a)) * size * rng.randf_range(0.2, 0.75)
				var fs := rng.randf_range(0.025, 0.04)
				_add_prim(parts, sph, Transform3D(Basis().scaled(Vector3(fs, fs * 0.6, fs)),
					Vector3(q.x + fo.x, 0.02 + hgt * 1.35, q.y + fo.y)), flowers[rng.randi() % flowers.size()])
	return _finish(parts)


## One instanced chunk per area, placed at the chunk centre with instance transforms
## relative to it: visibility ranges are measured from the node position, not per instance.
static func _multimesh(name: String, mesh: Mesh, xforms: Array, vis_range: float, shadows: bool) -> InstancedChunk:
	var center := Vector3.ZERO
	for xf in xforms:
		center += xf.origin
	center /= maxi(1, xforms.size())
	var mmi := InstancedChunk.new()
	mmi.name = name
	mmi.position = center
	mmi.instance_mesh = mesh
	mmi.transforms = InstancedChunk.pack(xforms, center)
	mmi.visibility_range_end = vis_range
	mmi.visibility_range_end_margin = vis_range * 0.1
	mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows \
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mmi
