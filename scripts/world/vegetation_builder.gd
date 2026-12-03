class_name VegetationBuilder
extends RefCounted
## Trees at the positions marked on the map (acacia-like, with trunk collision) and wild
## vegetation (shrubs, dry grass tufts, rocks) scattered where there are few houses.

const CHUNK := 96.0
const WILD_STEP := 3.0             # jittered grid spacing for wild vegetation
const WILD_DENSITY_RADIUS := 40.0  # look for houses within this radius...
const WILD_MAX_BUILDINGS := 2      # ...and only grow wild stuff if at most this many
const SEED := 20261203

# per wild type: [probability per grid point, visibility range]
const WILD_TYPES := {
	"shrub": [0.13, 300.0],
	"grass": [0.22, 160.0],
	"rock": [0.05, 200.0],
}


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
	for t in map.trees:
		var key := "%d|%.1f" % [int(t.trunk), t.crown]
		if not meshes.has(key):
			meshes[key] = tree_mesh(float(t.trunk), float(t.crown), mats)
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
		node.add_child(_multimesh("Trees_%s_%d_%d" % [gk[0].replace("|", "_"), gk[1].x, gk[1].y],
			meshes[gk[0]], groups[gk], 700.0, true))
	node.add_child(body)
	return node


static func tree_mesh(trunk_h: float, crown: float, mats: Dictionary) -> ArrayMesh:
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
	_add_prim(parts, sph, Transform3D(basis, Vector3(0, trunk_h + r * 0.15, 0)), mats.crown)
	return _finish(parts)


# ---------------------------------------------------------------------- wild --

static func _wild(map: MapData, mats: Dictionary) -> Node3D:
	var node := Node3D.new()
	node.name = "Wild"
	var meshes := {"shrub": _shrub_mesh(mats), "grass": _grass_mesh(mats), "rock": _rock_mesh(mats)}
	var green := Image.load_from_file(ProjectSettings.globalize_path(map.green_mask_path))
	var coast: Image = null
	if map.coast_mask_path != "":
		coast = Image.load_from_file(ProjectSettings.globalize_path(map.coast_mask_path))
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED + 1
	var groups := {}
	var counts := {"shrub": 0, "grass": 0, "rock": 0}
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
			if map.in_port(p, 2.0):
				continue
			if coast and type != "rock":   # no shrubs/grass on beaches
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
			if not map.area_at(p, ["pitch", "pool", "plaza", "stadium"]).is_empty():
				continue
			var n := map.normal_at(p.x, p.y)
			if type != "rock" and n.y < 0.85:
				continue
			var s := rng.randf_range(0.6, 1.4)
			var basis := Basis(Vector3.UP, rng.randf() * TAU)
			if type == "rock":
				basis = basis.rotated(Vector3.RIGHT, rng.randf_range(-0.3, 0.3))
				basis = basis.scaled(Vector3(s, s * rng.randf_range(0.5, 1.0), s * rng.randf_range(0.7, 1.3)))
			else:
				basis = basis.scaled(Vector3(s, s * rng.randf_range(0.8, 1.2), s))
			var pos := Vector3(p.x, map.height_at(p.x, p.y) - 0.05, p.y)
			var gk := [type, Vector2i(floori(p.x / CHUNK), floori(p.y / CHUNK))]
			if not groups.has(gk):
				groups[gk] = []
			groups[gk].append(Transform3D(basis, pos))
			counts[type] += 1
		z += WILD_STEP
	for gk in groups:
		node.add_child(_multimesh("%s_%d_%d" % [gk[0], gk[1].x, gk[1].y], meshes[gk[0]], groups[gk],
			WILD_TYPES[gk[0]][1], false))
	print("[bake] wild vegetation: ", counts)
	return node


static func _pick(roll: float, green: float) -> String:
	if green >= 0.5:
		return "grass" if roll < 0.45 else ("shrub" if roll < 0.5 else "")
	var acc := 0.0
	for type in WILD_TYPES:
		acc += WILD_TYPES[type][0]
		if roll < acc:
			return type
	return ""


static func _shrub_mesh(mats: Dictionary) -> ArrayMesh:
	var parts := {}
	var sph := SphereMesh.new()
	sph.radius = 1.0
	sph.height = 2.0
	sph.radial_segments = 7
	sph.rings = 3
	_add_prim(parts, sph, Transform3D(Basis().scaled(Vector3(0.7, 0.45, 0.6)), Vector3(0, 0.25, 0)), mats.shrub)
	_add_prim(parts, sph, Transform3D(Basis().scaled(Vector3(0.45, 0.35, 0.5)), Vector3(0.4, 0.2, 0.25)), mats.shrub)
	return _finish(parts)


static func _grass_mesh(mats: Dictionary) -> ArrayMesh:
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
		_add_prim(parts, cone, Transform3D(tilt, off + tilt * Vector3(0, 0.25, 0)), mats.grass)
	return _finish(parts)


static func _rock_mesh(mats: Dictionary) -> ArrayMesh:
	var parts := {}
	var sph := SphereMesh.new()
	sph.radius = 0.4
	sph.height = 0.6
	sph.radial_segments = 6
	sph.rings = 3
	_add_prim(parts, sph, Transform3D(Basis(), Vector3(0, 0.1, 0)), mats.rock)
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
