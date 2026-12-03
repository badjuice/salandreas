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
	return root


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
