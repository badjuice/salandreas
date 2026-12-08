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
const WILD_DENSITY_RADIUS := 40.0  # look for houses within this radius...
const WILD_MAX_BUILDINGS := 2      # ...and only grow wild stuff if at most this many
const SEED := 20261203

# per wild type: [probability per grid point, visibility range]
const WILD_TYPES := {
	"shrub": [0.075, 300.0],
	"calotropis": [0.025, 260.0],
	"succulent": [0.035, 160.0],
	"euphorbia": [0.012, 260.0],
	"deadbush": [0.03, 200.0],
	"grass": [0.22, 160.0],
	"rock": [0.05, 200.0],
}
const BEACH_TYPES := ["rock", "succulent"]
const TREE_SPECIES := ["acacia", "acacia", "prosopis", "tamarisk"]


## Trees and palms keep this far (m) off the edge of the carriageway.
const ROAD_KEEP_OUT := 0.8


static func build(map: MapData, mats: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "Vegetation"
	root.add_child(_trees(map, mats))
	root.add_child(_wild(map, mats))
	if not map.palms.is_empty():
		root.add_child(_palms(map, mats))
	return root


# --------------------------------------------------------------------- palms --

static func _palms(map: MapData, mats: Dictionary) -> Node3D:
	var node := Node3D.new()
	node.name = "Palms"
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED + 2
	var meshes := [palm_mesh(6.5, 0.9, mats), palm_mesh(8.0, 1.4, mats), palm_mesh(5.0, 0.5, mats)]
	var groups := {}
	var body := StaticBody3D.new()
	body.name = "PalmCollision"
	body.collision_layer = 1
	body.collision_mask = 0
	for k in map.palms.size():
		var p: Vector3 = map.palms[k]
		if map.near_bridge(Vector2(p.x, p.z), 2.5):
			continue
		if map.road_clearance(Vector2(p.x, p.z), false) < ROAD_KEEP_OUT:
			continue
		p.y = map.height_at(p.x, p.z) - 0.15
		var v := rng.randi() % meshes.size()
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
		# OSM trees that ended up on a carriageway (roads moved or made up): leave them out;
		# street trees on the sidewalk stay
		if map.road_clearance(Vector2(p0.x, p0.z), false) < ROAD_KEEP_OUT:
			skipped_on_road += 1
			continue
		var species: String = TREE_SPECIES[absi(hash(Vector2i(roundi(p0.x * 10), roundi(p0.z * 10)))) % TREE_SPECIES.size()]
		var tint := absi(hash(roundi(p0.x * 7 + p0.z * 13))) % 3
		var key := "%s|%d|%.1f|%d" % [species, int(t.trunk), t.crown, tint]
		if not meshes.has(key):
			meshes[key] = species_mesh(species, float(t.trunk), float(t.crown), mats, tint)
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
		shape.radius = 0.22 * s
		shape.height = float(t.trunk) * s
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
			var type := _pick(roll, g)
			if type == "":
				continue
			if map.height_at(p.x, p.y) < map.sea_level + 0.3:   # nothing in the sea
				continue
			if map.in_port(p, 2.0) or map.on_dev_island(p) or map.near_bridge(p, 1.5):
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
			var gk := [type, v, Vector2i(floori(p.x / CHUNK), floori(p.y / CHUNK))]
			if not groups.has(gk):
				groups[gk] = []
			groups[gk].append(Transform3D(basis, pos))
			counts[type] = counts.get(type, 0) + 1
		z += WILD_STEP
	for gk in groups:
		node.add_child(_multimesh("%s%d_%d_%d" % [gk[0], gk[1], gk[2].x, gk[2].y], meshes[gk[0]][gk[1]], groups[gk],
			WILD_TYPES[gk[0]][1], false))
	print("[bake] wild vegetation: ", counts)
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


static func _pick(roll: float, green: float) -> String:
	if green >= 0.5:
		return "grass" if roll < 0.45 else ("shrub" if roll < 0.5 else "")
	var acc := 0.0
	for type in WILD_TYPES:
		acc += WILD_TYPES[type][0]
		if roll < acc:
			return type
	return ""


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
	var wild := wild_meshes(mats)
	for type in wild:
		for i in wild[type].size():
			out.append(["%s (%d)" % [type, i + 1], wild[type][i]])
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
