class_name UnderwaterBuilder
extends RefCounted
## Life on the sea bed around the island and the islets: swaying algae (kelp-like ribbons),
## sea-grass meadows, rocks with weed, starfish, and schools of fish that circle on the GPU
## (shaders/fish.gdshader). Placed by water depth on a jittered grid, with noise patches so
## meadows and rocky spots alternate. Big boulders (2.5-9 m, with collision) are scattered
## over the irregular sea bed (tools/seabed.py).
## Culling: everything is chunked (CHUNK m) with short visibility ranges; nothing here casts
## shadows.

## 128 m groups (64 m made 45,000 nodes at about 7 KB each on the 11 x 7 km map); ranges count
## from a group's centre, so they grow by the extra half-diagonal (RANGE_EXTRA)
const CHUNK := 128.0
const RANGE_EXTRA := (CHUNK - 64.0) * 0.7071
const STEP := 2.5
const SEED := 9001
const PLANT_RANGE := 70.0
const FISH_RANGE := 55.0
const MAX_DEPTH := 18.0
const BOULDER_STEP := 16.0
const BOULDER_CHANCE := 0.16
const BOULDER_RANGE := 140.0

# type: [min depth, max depth, density inside a patch]
const TYPES := {
	"kelp": [2.0, MAX_DEPTH, 0.22],
	"seagrass": [0.8, 8.0, 0.55],
	"rock": [0.6, MAX_DEPTH, 0.05],
	"starfish": [1.0, MAX_DEPTH, 0.015],
}


static func build(map: MapData, mats: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "Underwater"
	var meshes := {
		"kelp": [_kelp_mesh(mats.kelp, 3.2), _kelp_mesh(mats.kelp, 2.0), _kelp_mesh(mats.kelp_alt, 4.2)],
		"seagrass": [_grass_mesh(mats.seagrass)],
		"rock": [_rock_mesh(mats), _rock_mesh2(mats)],
		"starfish": [_starfish_mesh(mats.starfish)],
	}
	var noise := FastNoiseLite.new()
	noise.seed = SEED
	noise.frequency = 0.03
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var groups := {}
	var counts := {}
	var z := map.origin.y + STEP
	while z < map.origin.y + map.size.y - STEP:
		var x := map.origin.x + STEP
		while x < map.origin.x + map.size.x - STEP:
			var p := Vector2(x, z) + Vector2(rng.randf_range(-0.5, 0.5), rng.randf_range(-0.5, 0.5)) * STEP
			x += STEP
			var ground := map.height_at(p.x, p.y)
			var depth := map.sea_level - ground
			if depth < 0.6 or depth > MAX_DEPTH:
				continue
			if map.in_port(p, 18.0):
				continue
			var nv := noise.get_noise_2d(p.x, p.y)        # -1..1: meadows vs rocky patches
			var roll := rng.randf()
			var type := ""
			if nv > 0.15:
				type = "seagrass" if depth < 8.0 and roll < TYPES.seagrass[2] else ""
			elif nv < -0.2:
				type = "kelp" if depth > 2.0 and roll < TYPES.kelp[2] else ("rock" if roll > 0.9 else "")
			if type == "" and roll < TYPES.rock[2]:
				type = "rock"
			if type == "" and roll > 1.0 - TYPES.starfish[2] and depth > 1.0:
				type = "starfish"
			if type == "":
				continue
			var v: int = rng.randi() % meshes[type].size()
			var s := rng.randf_range(0.7, 1.3)
			var basis := Basis(Vector3.UP, rng.randf() * TAU)
			if type == "rock":
				basis = basis.scaled(Vector3(s * 1.5, s * rng.randf_range(0.6, 1.2), s * 1.3))
			elif type == "kelp":
				# never poke out of the water
				var tall := 3.2 if v == 0 else (2.0 if v == 1 else 4.2)
				var k := minf(s, (depth - 0.5) / tall)
				basis = basis.scaled(Vector3(1, k, 1))
			else:
				basis = basis.scaled(Vector3(s, s, s))
			var n := map.normal_at(p.x, p.y)
			if type in ["rock", "starfish"]:
				basis = Basis(Quaternion(Vector3.UP, n)) * basis
			var gk := [type, v, Vector2i(floori(p.x / CHUNK), floori(p.y / CHUNK))]
			if not groups.has(gk):
				groups[gk] = []
			groups[gk].append(Transform3D(basis, Vector3(p.x, ground - 0.05, p.y)))
			counts[type] = counts.get(type, 0) + 1
		z += STEP
	for gk in groups:
		var mmi := VegetationBuilder._multimesh("%s%d_%d_%d" % [gk[0], gk[1], gk[2].x, gk[2].y],
			meshes[gk[0]][gk[1]], groups[gk], PLANT_RANGE + RANGE_EXTRA, false)
		root.add_child(mmi)
	var n_fish := _fish(root, map, mats, rng)
	var n_boulders := _boulders(root, map, mats, rng)
	print("[bake] underwater: ", counts, ", %d fish, %d boulders" % [n_fish, n_boulders])
	return root


## Schools of fish where the water is 3+ m deep, mostly near the shores.
static func _fish(root: Node3D, map: MapData, mats: Dictionary, rng: RandomNumberGenerator) -> int:
	var fish_mesh := _fish_mesh(mats.fish)
	var total := 0
	var schools := 0
	var tries := 0
	while schools < 90 and tries < 20000:
		tries += 1
		var p := map.origin + Vector2(rng.randf() * map.size.x, rng.randf() * map.size.y)
		var depth := map.sea_level - map.height_at(p.x, p.y)
		if depth < 3.0 or depth > MAX_DEPTH or map.in_port(p, 10.0):
			continue
		# near a shore: some shallow water within 60 m
		var near_shore := false
		for k in 8:
			var q := p + Vector2.from_angle(TAU * k / 8.0) * 50.0
			if map.sea_level - map.height_at(q.x, q.y) < 1.5:
				near_shore = true
				break
		if not near_shore:
			continue
		schools += 1
		var y := map.height_at(p.x, p.y) + rng.randf_range(1.0, maxf(1.2, depth - 1.5))
		var n := rng.randi_range(6, 18)
		var colour := float(rng.randi() % 4) / 4.0 + 0.1
		var size := rng.randf_range(0.6, 1.4)
		var speed := rng.randf_range(0.6, 1.6)
		var radius := rng.randf_range(2.0, 5.0)
		var xforms := []
		var custom := PackedFloat32Array()
		for i in n:
			var s := size * rng.randf_range(0.85, 1.15)
			xforms.append(Transform3D(Basis().scaled(Vector3(s, s, s)), Vector3(p.x, y + rng.randf_range(-0.6, 0.6), p.y)))
			custom.append_array([(radius + rng.randf_range(-1.0, 1.0)) / s, speed / s, rng.randf() * 1.2, colour])
		var mmi := VegetationBuilder._multimesh("Fish_%d" % schools, fish_mesh, xforms, FISH_RANGE, false)
		mmi.custom = custom
		# fish swim around the centre: grow the culling box by the orbit
		mmi.extra_cull_margin = radius + 2.0
		root.add_child(mmi)
		total += n
	return total


## Big rocks on a coarse jittered grid, more of them on ridges, half buried in the sand.
## One static body per chunk holds a sphere per boulder (you swim and drive around them).
static func _boulders(root: Node3D, map: MapData, mats: Dictionary, rng: RandomNumberGenerator) -> int:
	var meshes := [_boulder_mesh(mats.sea_rock, 11), _boulder_mesh(mats.sea_rock, 23), _boulder_mesh(mats.sea_rock, 37)]
	var groups := {}
	var bodies := {}
	var count := 0
	var noise := FastNoiseLite.new()
	noise.seed = SEED + 1
	noise.frequency = 0.012
	var z := map.origin.y
	while z < map.origin.y + map.size.y:
		var x := map.origin.x
		while x < map.origin.x + map.size.x:
			var p := Vector2(x, z) + Vector2(rng.randf(), rng.randf()) * BOULDER_STEP
			x += BOULDER_STEP
			var ground := map.height_at(p.x, p.y)
			var depth := map.sea_level - ground
			if depth < 3.0 or map.in_port(p, 25.0) or map.near_bridge(p, 6.0):
				continue
			var chance := BOULDER_CHANCE * (1.0 + 1.5 * maxf(0.0, noise.get_noise_2d(p.x, p.y)))
			if rng.randf() > chance:
				continue
			# never poke out of the water
			var size := minf(rng.randf_range(3.0, 10.0), (depth - 0.8) * 1.4)
			if size < 1.5:
				continue
			var v := rng.randi() % meshes.size()
			var basis := Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, rng.randf_range(-0.3, 0.3))
			basis = basis.scaled(Vector3(size, size * rng.randf_range(0.75, 1.1), size * rng.randf_range(0.7, 1.0)))
			var pos := Vector3(p.x, ground - size * 0.08, p.y)
			var ck := Vector2i(floori(p.x / CHUNK), floori(p.y / CHUNK))
			var gk := [v, ck]
			if not groups.has(gk):
				groups[gk] = []
			groups[gk].append(Transform3D(basis, pos))
			if not bodies.has(ck):
				var sb := StaticBody3D.new()
				sb.name = "BoulderBody_%d_%d" % [ck.x, ck.y]
				root.add_child(sb)
				bodies[ck] = sb
			var col := CollisionShape3D.new()
			var sph := SphereShape3D.new()
			sph.radius = size * 0.36
			col.shape = sph
			col.position = pos + Vector3.UP * size * 0.15
			(bodies[ck] as StaticBody3D).add_child(col)
			count += 1
		z += BOULDER_STEP
	for gk in groups:
		var mmi := VegetationBuilder._multimesh("Boulder%d_%d_%d" % [gk[0], gk[1].x, gk[1].y],
			meshes[gk[0]], groups[gk], BOULDER_RANGE + RANGE_EXTRA, false)
		root.add_child(mmi)
	return count


## A lumpy unit rock (about 1 m across): a sphere pushed in and out by noise, flat shaded.
static func _boulder_mesh(mat: Material, seed: int) -> ArrayMesh:
	var sph := SphereMesh.new()
	sph.radius = 0.5
	sph.height = 1.0
	sph.radial_segments = 10
	sph.rings = 6
	var arr := sph.get_mesh_arrays()
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var noise := FastNoiseLite.new()
	noise.seed = seed
	noise.frequency = 1.6
	for i in verts.size():
		var v := verts[i]
		var k := 1.0 + 0.32 * noise.get_noise_3dv(v * 2.0)
		verts[i] = v * k
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(mat)
	for i in idx.size():
		st.add_vertex(verts[idx[i]])
	st.generate_normals()
	return st.commit()


# ------------------------------------------------------------------ meshes --

static func _ribbon(parts: Dictionary, mat: Material, pts: Array, width: float, side: Vector3) -> void:
	if not parts.has(mat):
		parts[mat] = {"v": PackedVector3Array(), "n": PackedVector3Array(), "i": PackedInt32Array()}
	var part: Dictionary = parts[mat]
	var n := side.cross(Vector3.UP).normalized()
	for j in pts.size() - 1:
		var t0 := float(j) / (pts.size() - 1)
		var t1 := float(j + 1) / (pts.size() - 1)
		var w0 := width * (1.0 - t0 * 0.6)
		var w1 := width * (1.0 - t1 * 0.6)
		var a: Vector3 = pts[j]
		var b: Vector3 = pts[j + 1]
		var base: int = part.v.size()
		part.v.append_array([a - side * w0, a + side * w0, b + side * w1, b - side * w1])
		part.n.append_array([n, n, n, n])
		part.i.append_array([base, base + 1, base + 2, base, base + 2, base + 3])


static func _kelp_mesh(mat: Material, height: float) -> ArrayMesh:
	var parts := {}
	for k in 5:
		var a := TAU * k / 5.0 + 0.4 * k
		var off := Vector3(cos(a), 0, sin(a)) * 0.25
		var pts := []
		var h := height * (0.7 + 0.3 * sin(k * 2.1) * sin(k * 2.1))
		for j in 7:
			var t := j / 6.0
			pts.append(off + Vector3(sin(t * 3.0 + k) * 0.15, h * t, cos(t * 2.0 + k) * 0.15))
		_ribbon(parts, mat, pts, 0.12, Vector3(-sin(a), 0, cos(a)))
	return VegetationBuilder._finish(parts)


static func _grass_mesh(mat: Material) -> ArrayMesh:
	var parts := {}
	for k in 9:
		var a := TAU * k / 9.0 + k
		var off := Vector3(cos(a), 0, sin(a)) * (0.1 + 0.05 * (k % 3))
		var h := 0.35 + 0.08 * (k % 4)
		_ribbon(parts, mat, [off, off + Vector3(0.03, h * 0.5, 0), off + Vector3(0.08, h, 0.02)], 0.025,
			Vector3(-sin(a), 0, cos(a)))
	return VegetationBuilder._finish(parts)


static func _rock_mesh(mats: Dictionary) -> ArrayMesh:
	var parts := {}
	var sph := SphereMesh.new()
	sph.radius = 0.5
	sph.height = 0.7
	sph.radial_segments = 7
	sph.rings = 3
	VegetationBuilder._add_prim(parts, sph, Transform3D(Basis(), Vector3(0, 0.1, 0)), mats.sea_rock)
	# a few tufts of weed on top
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 0.06
	cone.height = 0.3
	cone.radial_segments = 4
	cone.rings = 1
	for k in 4:
		var a := TAU * k / 4.0
		VegetationBuilder._add_prim(parts, cone, Transform3D(Basis(), Vector3(cos(a) * 0.2, 0.5, sin(a) * 0.15)), mats.seagrass_static)
	return VegetationBuilder._finish(parts)


static func _rock_mesh2(mats: Dictionary) -> ArrayMesh:
	var parts := {}
	var box := BoxMesh.new()
	box.size = Vector3(0.8, 0.5, 0.6)
	VegetationBuilder._add_prim(parts, box, Transform3D(Basis(Vector3(0.3, 1, 0.2).normalized(), 0.6), Vector3(0, 0.15, 0)), mats.sea_rock)
	var sph := SphereMesh.new()
	sph.radius = 0.18
	sph.height = 0.3
	sph.radial_segments = 6
	sph.rings = 3
	# coral-like knobs (Cape Verde has small coral patches)
	for k in 3:
		VegetationBuilder._add_prim(parts, sph, Transform3D(Basis(), Vector3(-0.2 + 0.2 * k, 0.45, 0.1 * k)), mats.coral)
	return VegetationBuilder._finish(parts)


static func _starfish_mesh(mat: Material) -> ArrayMesh:
	var parts := {mat: {"v": PackedVector3Array(), "n": PackedVector3Array(), "i": PackedInt32Array()}}
	var part: Dictionary = parts[mat]
	var c := Vector3(0, 0.05, 0)
	for k in 10:
		var a0 := TAU * k / 10.0
		var a1 := TAU * (k + 1) / 10.0
		var r0 := 0.22 if k % 2 == 0 else 0.08
		var r1 := 0.08 if k % 2 == 0 else 0.22
		var base: int = part.v.size()
		part.v.append_array([c, Vector3(cos(a0) * r0, 0.02, sin(a0) * r0), Vector3(cos(a1) * r1, 0.02, sin(a1) * r1)])
		part.n.append_array([Vector3.UP, Vector3.UP, Vector3.UP])
		part.i.append_array([base, base + 2, base + 1])
	return VegetationBuilder._finish(parts)


## A small fish (about 30 cm), pointing along -Z.
static func _fish_mesh(mat: Material) -> ArrayMesh:
	var parts := {}
	var sph := SphereMesh.new()
	sph.radius = 1.0
	sph.height = 2.0
	sph.radial_segments = 6
	sph.rings = 4
	VegetationBuilder._add_prim(parts, sph, Transform3D(Basis().scaled(Vector3(0.05, 0.09, 0.15)), Vector3.ZERO), mat)
	var part: Dictionary = parts[mat]
	var base: int = part.v.size()
	# tail fin
	part.v.append_array([Vector3(0, 0, 0.12), Vector3(0, 0.08, 0.26), Vector3(0, -0.08, 0.26)])
	part.n.append_array([Vector3.RIGHT, Vector3.RIGHT, Vector3.RIGHT])
	part.i.append_array([base, base + 1, base + 2])
	return VegetationBuilder._finish(parts)
