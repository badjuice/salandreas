class_name ZooBuilder
extends RefCounted
## The zoo islet: every asset of the game laid out in one place, in context, with labels and
## scale references. Generated from the builders themselves, so new assets show up here on
## the next bake:
##  - vegetation: every tree species / palm / wild plant / rock variant (VegetationBuilder.catalog)
##  - animation zoo: one character per animation clip of the character library
##  - materials: a sphere and a cube for every material the bake made
##  - town: houses of 1-5 storeys (plain, recessed top floor, roof clutter), alley wall,
##    summit stone wall
##  - props: boats, port furniture, antennas, roof clutter
##  - aquarium: algae, sea grass, rocks, starfish, a school of fish
##  - lighting booths: the same character and materials under different lights
## Exhibits are culled with visibility ranges; the animated characters only animate while
## the camera is near (AnimShowcase).

const CHARACTER := "res://assets/characters/ual/AnimationLibrary_Godot_Standard.gltf"
const EXHIBIT_RANGE := 90.0
const SKIP_MATERIALS := ["sea", "terrain"]


static func build(map: MapData, mats: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "Zoo"
	var isl := map.island("zoo")
	if isl.is_empty():
		return root
	var mb := MeshBuilder.new()
	var y: float = isl.plateau
	var c: Vector2 = isl.center
	var half := map.island_flat_half(isl)
	var labels := Node3D.new()
	labels.name = "Labels"
	root.add_child(labels)
	var exhibits := Node3D.new()
	exhibits.name = "Exhibits"
	root.add_child(exhibits)
	DevKit.floor_slab(mb, mats, c, half, y + 0.02)
	var at := func(u: float, v: float) -> Vector3:
		return Vector3(c.x + u, y, c.y + v)
	var face_n := Vector2(0, -1)     # visitors come from the north (the big bridge)
	var yaw_n := DevKit.yaw_facing(face_n)

	# --- vegetation --------------------------------------------------------------------
	var cat := VegetationBuilder.catalog(mats)
	var trees := cat.filter(func(e): return e[0].begins_with("tree") or e[0].begins_with("palm"))
	var wild := cat.filter(func(e): return not (e[0].begins_with("tree") or e[0].begins_with("palm")))
	var u := -half.x + 3.0
	for e in trees:
		var g: Vector3 = at.call(u, -half.y + 6.0)
		var top := DevKit.plinth(mb, mats, g, Vector2(3.0, 3.0), 0.2)
		_mesh(exhibits, e[1], top, e[0])
		DevKit.label(labels, g + Vector3(0, 0.6, -1.7), e[0], 40, 0.006, yaw_n)
		u += (half.x * 2.0 - 6.0) / maxf(1.0, trees.size() - 1)
	u = -half.x + 3.0
	for e in wild:
		var g: Vector3 = at.call(u, -half.y + 14.0)
		var top := DevKit.plinth(mb, mats, g, Vector2(1.8, 1.8), 0.3)
		_mesh(exhibits, e[1], top, e[0])
		DevKit.label(labels, g + Vector3(0, 0.7, -1.1), e[0], 36, 0.005, yaw_n)
		u += 3.0
	DevKit.scale_ref(mb, labels, mats, at.call(u + 1.0, -half.y + 14.0))
	DevKit.plaque(mb, labels, mats, at.call(u + 5.5, -half.y + 14.0), face_n, "VEGETATION",
		"All plant and rock variants (VegetationBuilder.catalog). Trees: acacia, Prosopis, tamarisk in 3 tints. Wild: shrubs, Calotropis, succulents, euphorbias, dead bushes, grass, rocks.", 3.6, 1.6)

	# --- animation zoo ---------------------------------------------------------------------
	var anims := _animation_names()
	var per_row := ceili(anims.size() / 2.0)
	for i in anims.size():
		var row := i / per_row
		var col := i % per_row
		var g: Vector3 = at.call(-half.x + 3.0 + col * ((half.x * 2.0 - 6.0) / maxf(1.0, per_row - 1)), -half.y + 21.0 + row * 5.0)
		var top := DevKit.plinth(mb, mats, g, Vector2(1.6, 1.6), 0.15)
		var show := AnimShowcase.new()
		show.name = "Anim_" + anims[i]
		show.animation = anims[i]
		show.position = top
		show.rotation.y = PI       # the model faces +Z after the import; turn it to the visitors
		var model: Node3D = (load(CHARACTER) as PackedScene).instantiate()
		show.add_child(model)
		exhibits.add_child(show)
		DevKit.label(labels, g + Vector3(0, 2.3, 0), anims[i], 36, 0.005, yaw_n)
	DevKit.plaque(mb, labels, mats, at.call(half.x - 2.0, -half.y + 23.5), Vector2(-1, 0), "ANIMATIONS",
		"%d clips of the character library (Quaternius UAL, CC0), one per plinth. They animate only when you are near." % anims.size(), 3.0, 1.3)

	# --- materials ---------------------------------------------------------------------------
	var keys := []
	for k in mats:
		if mats[k] is Material and not k in SKIP_MATERIALS:
			keys.append(k)
	for k in mats.get("walls", []).size():
		keys.append("walls/%d" % k)
	for k in mats.get("kind_walls", {}):
		keys.append("kind_walls/" + k)
	var sphere := SphereMesh.new()
	sphere.radius = 0.35
	sphere.height = 0.7
	var cube := BoxMesh.new()
	cube.size = Vector3(0.6, 0.6, 0.6)
	var mx := -half.x + 2.0
	var mz := 2.0
	for i in keys.size():
		var key: String = keys[i]
		var mat: Material
		if key.begins_with("walls/"):
			mat = mats.walls[int(key.get_slice("/", 1))]
		elif key.begins_with("kind_walls/"):
			mat = mats.kind_walls[key.get_slice("/", 1)]
		else:
			mat = mats[key]
		var g: Vector3 = at.call(mx + (i % 16) * 2.2, mz + (i / 16) * 2.6)
		var s := MeshInstance3D.new()
		s.mesh = sphere
		s.material_override = mat
		s.position = g + Vector3(-0.4, 0.4, 0)
		s.visibility_range_end = 50.0
		exhibits.add_child(s)
		var b := MeshInstance3D.new()
		b.mesh = cube
		b.material_override = mat
		b.position = g + Vector3(0.45, 0.3, 0)
		b.visibility_range_end = 50.0
		exhibits.add_child(b)
		DevKit.label(labels, g + Vector3(0, 1.05, 0), key, 28, 0.0045, yaw_n)
	DevKit.plaque(mb, labels, mats, at.call(mx - 0.5 + 16 * 2.2, mz + 1.0), Vector2(-1, 0), "MATERIALS",
		"Every material of the bake (assets/materials/*.tres): %d of them." % keys.size(), 2.6, 1.0)

	# --- town pieces: buildings, walls -------------------------------------------------------
	var wall: Material = mats.walls[0]
	var bx := 6.0
	for st: int in [1, 2, 3, 4, 5]:
		var g: Vector3 = at.call(bx, 3.0)
		var fp := PackedVector2Array([Vector2(g.x - 2.5, g.z - 3), Vector2(g.x + 2.5, g.z - 3), Vector2(g.x + 2.5, g.z + 3), Vector2(g.x - 2.5, g.z + 3)])
		var b := {"footprint": fp, "base": y, "top_ground": y, "height": st * 3.05, "storeys": st, "parapet": 0.45,
			"upper_height": 0.0, "roof": []}
		if st == 3:
			b.upper = PackedVector2Array([Vector2(g.x - 1.3, g.z - 0.5), Vector2(g.x + 1.6, g.z - 0.5), Vector2(g.x + 1.6, g.z + 2.4), Vector2(g.x - 1.3, g.z + 2.4)])
			b.upper_height = 3.05
		if st == 2:
			b.roof = [{"type": "tank", "pos": [g.x - 1.0, g.z + 1.5], "size": 0.7}, {"type": "hut", "pos": [g.x + 1.0, g.z - 1.0], "size": 2.2, "angle": 0.0},
				{"type": "rebar", "points": [[g.x - 2.2, g.z - 2.7], [g.x + 2.2, g.z - 2.7], [g.x + 2.2, g.z + 2.7], [g.x - 2.2, g.z + 2.7]]}]
		BuildingBuilder._building(mb, b, mats.walls[st % mats.walls.size()], mats.roof, [])
		if not b.roof.is_empty():
			BuildingBuilder._roof_details(mb, b, wall, mats)
		DevKit.label(labels, g + Vector3(0, 1.0, -3.3), "%d storey%s%s" % [st, "s" if st > 1 else "", " + recessed top" if st == 3 else (" + roof clutter" if st == 2 else "")], 36, 0.005, yaw_n)
		bx += 7.0
	WallBuilder._alley(mb, {"a": Vector2(c.x + bx - 1.0, c.y + 1.0), "b": Vector2(c.x + bx + 2.5, c.y + 1.0), "base": y, "height": 3.7, "door": true}, mats)
	DevKit.label(labels, at.call(bx + 0.75, 0.3) + Vector3(0, 4.3, 0), "alley wall 3.7 m", 36, 0.005, yaw_n)
	var s0: Vector3 = at.call(bx - 1.0, 6.0)
	var s1: Vector3 = at.call(bx + 3.0, 6.5)
	WallBuilder._stone_segment(mb, s0, s1, 1.05, mats.stone_wall, mats.stone_cap)
	DevKit.label(labels, (s0 + s1) * 0.5 + Vector3(0, 1.6, 0), "summit stone wall", 36, 0.005, yaw_n)

	# --- props: boats, port furniture, antennas -------------------------------------------
	var pz := 13.0
	var px := 4.0
	for spec in [[Color(0.12, 0.35, 0.62), Color(0.95, 0.85, 0.2), true], [Color(0.85, 0.2, 0.15), Color(0.95, 0.95, 0.9), false],
			[Color(0.15, 0.55, 0.35), Color(0.95, 0.6, 0.15), true]]:
		var g: Vector3 = at.call(px, pz)
		var top := DevKit.plinth(mb, mats, g, Vector2(2.4, 5.6), 0.4)
		_mesh(exhibits, PortBuilder.boat_mesh(mats, spec[0], spec[1], spec[2]), top, "boat")
		px += 3.4
	DevKit.label(labels, at.call(px - 6.8, pz - 3.3) + Vector3(0, 1.0, 0), "fishing boats (PortBuilder.boat_mesh)", 36, 0.005, yaw_n)
	var g2: Vector3 = at.call(px + 1.0, pz)
	LandmarkBuilder._box(mb, mats.crate, g2, Vector3(1.0, 0.8, 1.0), Vector2.RIGHT, true)
	LandmarkBuilder._prism(mb, mats.barrel, g2 + Vector3(1.6, 0, 0), 0.32, 0.32, 0.9, 10, 0.0, true)
	LandmarkBuilder._prism(mb, mats.bollard, g2 + Vector3(2.8, 0, 0), 0.18, 0.13, 0.6, 8, 0.0, true)
	PortBuilder._lamp(mb, mats, g2 + Vector3(4.2, 0, 0), Vector2(0, -1))
	DevKit.label(labels, g2 + Vector3(2.0, 1.5, -1.0), "crate · barrel · bollard · lamp", 36, 0.005, yaw_n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	var ax := 6.0
	var az := 24.0
	AntennaBuilder._lattice(mb, mats, at.call(ax, az), 12.0, 1.4, rng)
	DevKit.label(labels, at.call(ax, az - 2.5) + Vector3(0, 1.0, 0), "lattice tower", 36, 0.005, yaw_n)
	AntennaBuilder._monopole(mb, mats, at.call(ax + 7.0, az), 12.0, rng)
	DevKit.label(labels, at.call(ax + 7.0, az - 2.5) + Vector3(0, 1.0, 0), "monopole", 36, 0.005, yaw_n)
	AntennaBuilder._ground_dishes(mb, mats, at.call(ax + 14.0, az), face_n, rng)
	DevKit.label(labels, at.call(ax + 14.0, az - 2.5) + Vector3(0, 1.0, 0), "ground dishes", 36, 0.005, yaw_n)
	AntennaBuilder._shelter(mb, mats, at.call(ax + 21.0, az), face_n)
	DevKit.label(labels, at.call(ax + 21.0, az - 2.5) + Vector3(0, 3.6, 0), "equipment shelter", 36, 0.005, yaw_n)
	var roofp := DevKit.plinth(mb, mats, at.call(ax + 28.0, az), Vector2(5.0, 2.0), 1.0)
	AntennaBuilder._yagi_mast(mb, mats, roofp + Vector3(-1.6, 0, 0), rng)
	AntennaBuilder._roof_dish(mb, mats, roofp, face_n)
	AntennaBuilder._whips(mb, mats, roofp + Vector3(1.6, 0, 0), rng)
	DevKit.label(labels, roofp + Vector3(0, 0.4, -1.3), "roof antennas: yagi · dish · whips", 36, 0.005, yaw_n)

	# --- aquarium ---------------------------------------------------------------------------
	_aquarium(mb, exhibits, labels, mats, at.call(-half.x + 8.0, half.y - 6.0), yaw_n)
	# --- lighting booths ------------------------------------------------------------------
	var lights := [["warm lamp", Color(1.0, 0.75, 0.45), 2.5], ["cold light", Color(0.65, 0.8, 1.0), 2.5], ["dark", Color(0.3, 0.3, 0.4), 0.4]]
	for i in lights.size():
		_booth(mb, exhibits, labels, mats, at.call(-half.x + 22.0 + i * 7.0, half.y - 5.0), lights[i], anims)

	# --- way in: title, pads -------------------------------------------------------------------
	DevKit.label(labels, at.call(0, -half.y - 3.0) + Vector3(0, 4.5, 0), "ZOO  ·  TODOS OS ASSETS", 128, 0.012, yaw_n, false, Color(1.0, 0.85, 0.35))
	GymBuilder._pads(mb, root, mats, map, at.call(half.x - 4.0, half.y - 8.0), "zoo")

	var mi := MeshInstance3D.new()
	mi.name = "ZooMesh"
	mi.mesh = mb.commit()
	mi.visibility_range_end = 600.0
	root.add_child(mi)
	root.add_child(mb.make_collision_body("ZooCollision"))
	print("[bake] zoo: %d plants, %d animations, %d materials" % [cat.size(), anims.size(), keys.size()])
	return root


static func _mesh(parent: Node, mesh: Mesh, pos: Vector3, name: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = name.validate_node_name()
	mi.mesh = mesh
	mi.position = pos
	mi.visibility_range_end = EXHIBIT_RANGE
	parent.add_child(mi)
	return mi


static func _animation_names() -> PackedStringArray:
	var scene: Node = (load(CHARACTER) as PackedScene).instantiate()
	var ap: AnimationPlayer = scene.find_child("AnimationPlayer", true, false)
	var out := PackedStringArray()
	if ap:
		for a in ap.get_animation_list():
			if a != "RESET":
				out.append(a)
	scene.free()
	out.sort()
	return out


static func _aquarium(mb: MeshBuilder, parent: Node, labels: Node, mats: Dictionary, g: Vector3, yaw: float) -> void:
	var size := Vector3(10.0, 3.0, 5.0)
	LandmarkBuilder._box(mb, mats.dev_grey, g - Vector3(0, 0.1, 0), Vector3(size.x + 0.4, 0.6, size.z + 0.4), Vector2.RIGHT, true)
	var floor_y := g.y + 0.5
	LandmarkBuilder._box(mb, mats.sand, Vector3(g.x, floor_y - 0.05, g.z), Vector3(size.x, 0.1, size.z), Vector2.RIGHT, false)
	# glass walls (collision so nobody walks in)
	var glass := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	glass.mesh = box
	glass.material_override = mats.aquarium_glass
	glass.position = Vector3(g.x, floor_y + size.y * 0.5, g.z)
	parent.add_child(glass)
	var x0 := g.x - size.x * 0.5
	var x1 := g.x + size.x * 0.5
	var z0 := g.z - size.z * 0.5
	var z1 := g.z + size.z * 0.5
	var ring := [Vector2(x0, z0), Vector2(x1, z0), Vector2(x1, z1), Vector2(x0, z1)]
	for i in 4:
		var a: Vector2 = ring[i]
		var b: Vector2 = ring[(i + 1) % 4]
		var top := floor_y + size.y
		mb.add_collision_quad(Vector3(a.x, floor_y, a.y), Vector3(b.x, floor_y, b.y), Vector3(b.x, top, b.y), Vector3(a.x, top, a.y))
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for k in 18:
		var p := Vector3(g.x + rng.randf_range(-4.5, 4.5), floor_y, g.z + rng.randf_range(-2.2, 2.2))
		var m: Mesh = UnderwaterBuilder._kelp_mesh(mats.kelp, 2.4) if k < 6 else (UnderwaterBuilder._grass_mesh(mats.seagrass) if k < 14 else UnderwaterBuilder._rock_mesh(mats))
		_mesh(parent, m, p, "aqua_%d" % k)
	_mesh(parent, UnderwaterBuilder._starfish_mesh(mats.starfish), Vector3(g.x + 1.0, floor_y + 0.02, g.z + 1.0), "starfish")
	var xforms := []
	var custom := PackedFloat32Array()
	for i in 14:
		xforms.append(Transform3D(Basis().scaled(Vector3(1.4, 1.4, 1.4)), Vector3(g.x, floor_y + 1.4 + rng.randf_range(-0.5, 0.5), g.z)))
		custom.append_array([rng.randf_range(1.2, 1.6), 0.8, rng.randf() * TAU, float(i % 4) / 4.0 + 0.1])
	var fish := VegetationBuilder._multimesh("AquariumFish", UnderwaterBuilder._fish_mesh(mats.fish), xforms, EXHIBIT_RANGE, false)
	fish.custom = custom
	fish.extra_cull_margin = 3.0
	parent.add_child(fish)
	DevKit.label(labels, g + Vector3(0, 4.2, -size.z * 0.5), "AQUARIUM: algae · sea grass · rocks · starfish · fish (GPU schools)", 40, 0.006, yaw)


static func _booth(mb: MeshBuilder, parent: Node, labels: Node, mats: Dictionary, g: Vector3, spec: Array, anims: PackedStringArray) -> void:
	# open towards the north
	LandmarkBuilder._box(mb, mats.dev_panel, g + Vector3(0, 0, 2.5), Vector3(6.0, 3.6, 0.2), Vector2.RIGHT, true)
	for s: float in [-1.0, 1.0]:
		LandmarkBuilder._box(mb, mats.dev_panel, g + Vector3(s * 3.0, 0, 0), Vector3(0.2, 3.6, 5.0), Vector2.RIGHT, true)
	LandmarkBuilder._box(mb, mats.dev_panel, g + Vector3(0, 3.6, 0), Vector3(6.2, 0.2, 5.2), Vector2.RIGHT, true)
	var show := AnimShowcase.new()
	show.animation = "Idle" if "Idle" in anims else anims[0]
	show.position = g + Vector3(-1.0, 0, 0.8)
	show.rotation.y = PI
	show.add_child((load(CHARACTER) as PackedScene).instantiate())
	parent.add_child(show)
	var k := 0
	for m in [mats.walls[0], mats.metal, mats.glass, mats.crown]:
		var s := MeshInstance3D.new()
		var sp := SphereMesh.new()
		sp.radius = 0.3
		sp.height = 0.6
		s.mesh = sp
		s.material_override = m
		s.position = g + Vector3(0.6 + (k % 2) * 0.8, 0.3 + (k / 2) * 0.7, 0.8)
		s.visibility_range_end = 50.0
		parent.add_child(s)
		k += 1
	var l := OmniLight3D.new()
	l.light_color = spec[1]
	l.light_energy = spec[2]
	l.omni_range = 6.0
	l.position = g + Vector3(0, 3.1, 0.5)
	l.distance_fade_enabled = true
	l.distance_fade_begin = 40.0
	l.distance_fade_length = 10.0
	parent.add_child(l)
	DevKit.label(labels, g + Vector3(0, 3.95, -2.5), "light: " + spec[0], 40, 0.006, DevKit.yaw_facing(Vector2(0, -1)))
