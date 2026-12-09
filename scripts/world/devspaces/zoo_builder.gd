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
##  - vehicles: every model on a plinth, in its first catalogue colour (display copies)
##  - antennas 2: radar cube with its turning dish, radome, weather mast, log-periodic
##  - texture pack: every wall palette, its plinth band, roof, asphalt, calçada, cobbles
##  - street furniture: lawn chair, table and cocktail, a pane of breakable glass, a ladder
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
	DevKit.plaque(mb, labels, mats, at.call(u + 5.5, -half.y + 14.0), face_n, "VEGETATION", "Every plant and rock", 3.0, 1.0)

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
	DevKit.plaque(mb, labels, mats, at.call(half.x - 2.0, -half.y + 23.5), Vector2(-1, 0), "ANIMATIONS", "%d clips, one per plinth" % anims.size(), 3.0, 1.0)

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
	DevKit.plaque(mb, labels, mats, at.call(mx + 15 * 2.2 + 1.5, mz - 2.0), face_n, "MATERIALS", "All %d of them" % keys.size(), 2.6, 1.0)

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
	DevKit.label(labels, at.call(px - 6.8, pz - 3.3) + Vector3(0, 1.0, 0), "fishing boats", 36, 0.005, yaw_n)
	var g2: Vector3 = at.call(px + 1.0, pz)
	LandmarkBuilder._box(mb, mats.crate, g2, Vector3(1.0, 0.8, 1.0), Vector2.RIGHT, true)
	LandmarkBuilder._prism(mb, mats.barrel, g2 + Vector3(1.6, 0, 0), 0.32, 0.32, 0.9, 10, 0.0, true)
	LandmarkBuilder._prism(mb, mats.bollard, g2 + Vector3(2.8, 0, 0), 0.18, 0.13, 0.6, 8, 0.0, true)
	PortBuilder._lamp(mb, mats, g2 + Vector3(4.2, 0, 0), Vector2(0, -1))
	DevKit.label(labels, g2 + Vector3(2.0, 1.5, -1.0), "port props", 36, 0.005, yaw_n)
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
	DevKit.label(labels, roofp + Vector3(0, 0.4, -1.3), "roof antennas", 36, 0.005, yaw_n)

	# --- vehicles -----------------------------------------------------------------------------
	var vx := -half.x + 7.0
	for id: String in VehicleCatalog.IDS:
		var g: Vector3 = at.call(vx, -7.0)
		var top := DevKit.plinth(mb, mats, g, Vector2(4.0, 7.0), 0.15)
		_vehicle_copy(exhibits, id, top)
		DevKit.label(labels, g + Vector3(0, 0.7, -4.0), VehicleCatalog.title(id), 40, 0.005, yaw_n)
		vx += 11.0
	DevKit.plaque(mb, labels, mats, at.call(vx - 2.0, -7.0), face_n, "VEHICLES", "%d models, as parked in town" % VehicleCatalog.IDS.size(), 3.0, 1.0)
	# --- antennas 2 ----------------------------------------------------------------------------
	var a2z := 32.0
	AntennaBuilder._radar_cube(mb, mats, exhibits, at.call(10.0, a2z), face_n)
	DevKit.label(labels, at.call(10.0, a2z - 5.5) + Vector3(0, 1.0, 0), "radar cube (dish turns)", 36, 0.005, yaw_n)
	AntennaBuilder._radome(mb, mats, at.call(22.0, a2z), face_n)
	DevKit.label(labels, at.call(22.0, a2z - 4.0) + Vector3(0, 1.0, 0), "radome", 36, 0.005, yaw_n)
	AntennaBuilder._met_mast(mb, mats, at.call(30.0, a2z))
	DevKit.label(labels, at.call(30.0, a2z - 2.5) + Vector3(0, 1.0, 0), "weather mast", 36, 0.005, yaw_n)
	AntennaBuilder._log_periodic(mb, mats, at.call(37.0, a2z), face_n, rng)
	DevKit.label(labels, at.call(37.0, a2z - 2.5) + Vector3(0, 1.0, 0), "log-periodic", 36, 0.005, yaw_n)
	# --- texture pack ---------------------------------------------------------------------------
	var tx := -half.x + 2.0
	var swatches := []
	if mats.has("wall_by"):
		for pal: String in BuildingBuilder.PALETTES:
			swatches.append([pal, mats.wall_by[pal]])
			swatches.append([pal + " band", mats.band_by[pal]])
	for k: String in ["roof", "road", "sidewalk", "sidewalk_cobble", "plaza"]:
		if mats.has(k):
			swatches.append([{"road": "asphalt", "sidewalk": "calçada", "sidewalk_cobble": "cobbles"}.get(k, k), mats[k]])
	for sw: Array in swatches:
		var g: Vector3 = at.call(tx, -1.5)
		# a 1.5 m panel on two legs facing the visitors, UVs as on a 3 m wall tile
		var p0 := g + Vector3(-0.75, 0.4, 0)
		var p1 := g + Vector3(0.75, 0.4, 0)
		mb.add_quad(sw[1], p0 + Vector3.UP * 1.5, p1 + Vector3.UP * 1.5, p1, p0, Vector3(0, 0, -1),
			Vector2(0, 0), Vector2(0.5, 0), Vector2(0.5, 0.5), Vector2(0, 0.5))
		mb.add_quad(mats.dev_grey, p1 + Vector3.UP * 1.5 + Vector3(0, 0, 0.04), p0 + Vector3.UP * 1.5 + Vector3(0, 0, 0.04),
			p0 + Vector3(0, 0, 0.04), p1 + Vector3(0, 0, 0.04), Vector3(0, 0, 1))
		DevKit.label(labels, g + Vector3(0, 2.15, -0.05), sw[0], 30, 0.0045, yaw_n)
		tx += 1.75
		if tx > -half.x + 2.0 + 1.75 * 15:
			break
	# --- street furniture ------------------------------------------------------------------
	var fm := PalmIsletBuilder._mats()
	var fz := -7.0
	var fx := vx + 6.0
	PalmIsletBuilder._lounger(mb, fm, at.call(fx, fz), Vector2(0, -1))
	var ttop := PalmIsletBuilder._table(mb, fm, at.call(fx + 1.1, fz - 0.4))
	PalmIsletBuilder._cocktail(mb, fm, ttop)
	DevKit.label(labels, at.call(fx + 0.5, fz - 1.6) + Vector3(0, 1.2, 0), "lawn chair, table, cocktail", 36, 0.005, yaw_n)
	var gp: Vector3 = at.call(fx + 5.0, fz)
	exhibits.add_child(BreakableGlass.make(Vector3(1.6, 1.6, 0.05), gp + Vector3(0, 0.2, 0), Vector2.RIGHT))
	DevKit.label(labels, gp + Vector3(0, 2.3, -0.3), "breakable glass (punch it)", 36, 0.005, yaw_n)
	var lw: Vector3 = at.call(fx + 9.0, fz + 0.6)
	LandmarkBuilder._box(mb, mats.dev_grey, lw, Vector3(2.0, 4.0, 0.4), Vector2.RIGHT, true)
	DevKit.ladder(mb, exhibits, mats, lw - Vector3(0, 0, 0.2), Vector3(0, 0, -1), lw.y + 4.0)
	DevKit.label(labels, lw + Vector3(0, 4.6, -0.6), "ladder", 36, 0.005, yaw_n)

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
	DevKit.check_signs(mb, root, "zoo")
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


## A still copy of a vehicle model (its meshes only, no physics), painted in its first
## catalogue colour, standing on `top`.
static func _vehicle_copy(parent: Node, id: String, top: Vector3) -> void:
	var path := VehicleCatalog.scene_path(id)
	if not ResourceLoader.exists(path):
		return
	var src: Node3D = (load(path) as PackedScene).instantiate()
	var copy := Node3D.new()
	copy.name = "Vehicle_" + id
	copy.position = top
	var colors: Array = VehicleCatalog.spec(id).get("colors", [Color.WHITE])
	var paint: StandardMaterial3D = null
	var stack: Array = [[src, Transform3D()]]
	while not stack.is_empty():
		var e: Array = stack.pop_back()
		var n: Node = e[0]
		var xf: Transform3D = e[1]
		for ch in n.get_children():
			if not (ch is Node3D):
				continue
			var cx: Transform3D = xf * (ch as Node3D).transform
			if ch is MeshInstance3D and (ch as MeshInstance3D).mesh and (ch as Node3D).visible:
				var mi := MeshInstance3D.new()
				mi.mesh = (ch as MeshInstance3D).mesh
				mi.transform = cx
				mi.visibility_range_end = EXHIBIT_RANGE
				for k in mi.mesh.get_surface_count():
					var m := mi.mesh.surface_get_material(k)
					if m and m.resource_name == "veh_paint":
						if paint == null:
							paint = (m as StandardMaterial3D).duplicate()
							paint.albedo_color = colors[0]
						mi.set_surface_override_material(k, paint)
				copy.add_child(mi)
			stack.append([ch, cx])
	src.free()
	parent.add_child(copy)


static func _aquarium(mb: MeshBuilder, parent: Node, labels: Node, mats: Dictionary, g: Vector3, yaw: float) -> void:
	var size := Vector3(10.0, 2.6, 5.0)      # rim 3.3 m above the ground, 2.7 m above the tank floor: reachable both ways
	# the plinth: a step 1 m wide all round (a narrow lip let a climber stand half inside the glass)
	LandmarkBuilder._box(mb, mats.dev_grey, g - Vector3(0, 0.1, 0), Vector3(size.x + 2.0, 0.6, size.z + 2.0), Vector2.RIGHT, true)
	var floor_y := g.y + 0.5
	LandmarkBuilder._box(mb, mats.sand, Vector3(g.x, floor_y - 0.05, g.z), Vector3(size.x, 0.1, size.z), Vector2.RIGHT, false)
	# the glass (and the water look)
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
	var ty := floor_y + size.y
	# solid glass walls (both faces: the climbing checks see them from inside too), open on top,
	# with a stone rim to stand on: climb up from outside, drop in, grab the rim from inside and
	# climb back out
	const T := 0.14                      # glass thickness
	const RIM := 0.5                     # rim width (room to stand)
	for w: Array in [[Vector3(g.x, floor_y, z0), Vector3(size.x + T, size.y, T)],
			[Vector3(g.x, floor_y, z1), Vector3(size.x + T, size.y, T)],
			[Vector3(x0, floor_y, g.z), Vector3(T, size.y, size.z + T)],
			[Vector3(x1, floor_y, g.z), Vector3(T, size.y, size.z + T)]]:
		_collision_box(mb, w[0], w[1])
	for w: Array in [[Vector3(g.x, ty, z0), Vector3(size.x + RIM, 0.12, RIM)],
			[Vector3(g.x, ty, z1), Vector3(size.x + RIM, 0.12, RIM)],
			[Vector3(x0, ty, g.z), Vector3(RIM, 0.12, size.z - RIM)],
			[Vector3(x1, ty, g.z), Vector3(RIM, 0.12, size.z - RIM)]]:
		LandmarkBuilder._box(mb, mats.dev_grey, w[0], w[1], Vector2.RIGHT, true)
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
	DevKit.label(labels, g + Vector3(0, 4.2, -size.z * 0.5), "AQUARIUM", 40, 0.006, yaw)


## An invisible solid box (collision only), from the middle of its bottom face.
static func _collision_box(mb: MeshBuilder, base: Vector3, size: Vector3) -> void:
	var h := size * 0.5
	var c := base + Vector3(0, h.y, 0)
	var p := func(x: float, y: float, z: float) -> Vector3: return c + Vector3(x * h.x, y * h.y, z * h.z)
	var faces := [
		[p.call(-1, 1, -1), p.call(1, 1, -1), p.call(1, 1, 1), p.call(-1, 1, 1)],
		[p.call(-1, -1, 1), p.call(1, -1, 1), p.call(1, -1, -1), p.call(-1, -1, -1)],
		[p.call(-1, -1, -1), p.call(1, -1, -1), p.call(1, 1, -1), p.call(-1, 1, -1)],
		[p.call(1, -1, 1), p.call(-1, -1, 1), p.call(-1, 1, 1), p.call(1, 1, 1)],
		[p.call(-1, -1, 1), p.call(-1, -1, -1), p.call(-1, 1, -1), p.call(-1, 1, 1)],
		[p.call(1, -1, -1), p.call(1, -1, 1), p.call(1, 1, 1), p.call(1, 1, -1)],
	]
	for f: Array in faces:
		mb.add_collision_quad(f[0], f[1], f[2], f[3])
		mb.add_collision_quad(f[3], f[2], f[1], f[0])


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
