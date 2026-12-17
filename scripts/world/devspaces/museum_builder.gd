class_name MuseumBuilder
extends RefCounted
## The museum islet: things to look at, with one-line captions.
## A scale model of Espargos (terrain, buildings, roads, sea) and live exhibits: the
## player's body, a bobbing boat, a fish tank, the alley-wall rule and culling.

const MODEL_SCALE := 1.0 / 60.0
const MODEL_VEX := 2.0          # vertical exaggeration so the relief reads


static func build(map: MapData, mats: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "Museum"
	var isl := map.island("museum")
	if isl.is_empty():
		return root
	var mb := MeshBuilder.new()
	var y: float = isl.plateau
	var c: Vector2 = isl.center
	var half := map.island_flat_half(isl)
	var labels := Node3D.new()
	labels.name = "Labels"
	root.add_child(labels)
	var live := Node3D.new()
	live.name = "Exhibits"
	root.add_child(live)
	DevKit.floor_slab(mb, mats, c, half, y + 0.02)
	var at := func(u: float, v: float) -> Vector3:
		return Vector3(c.x + u, y, c.y + v)
	var north := Vector2(0, -1)

	# --- live exhibits --------------------------------------------------------------------------
	var vrow := 8.0

	# --- the town model: as big as fits between the back wall and the exhibit row (1:60 at most;
	# the map grew past what fits at 1:60 when the second export was merged in) -----------------
	# (the exhibit plaques need 3 m of clear view in front of them: the table ends ~3.5 m short)
	var room := Vector2(half.x * 2.0 - 6.0, half.y + vrow - 12.0)
	var sc := minf(MODEL_SCALE, minf(room.x / map.size.x, room.y / map.size.y))
	_model(mb, labels, mats, map, at.call(0.0, (-half.y + 2.0 + vrow - 9.0) * 0.5), sc)
	_body_rules(mb, live, labels, mats, at.call(-half.x + 5.0, vrow), north)
	_boat(mb, live, labels, mats, at.call(-half.x + 15.0, vrow), north)
	_fish_column(mb, live, labels, mats, at.call(-half.x + 25.0, vrow), north)
	_alley_rule(mb, labels, mats, at.call(-half.x + 37.0, vrow), north)
	_culling(mb, live, labels, mats, at.call(half.x - 10.0, vrow), north)
	# second row (0.15): what decides a wall's colour, how traffic drives, the glass
	var row2 := vrow + 10.0
	_palettes(mb, labels, mats, map, at.call(-half.x + 24.0, row2), north)
	_traffic(mb, live, labels, mats, at.call(-half.x + 40.0, row2), north)
	var gp: Vector3 = at.call(-half.x + 52.0, row2)
	live.add_child(BreakableGlass.make(Vector3(2.0, 2.0, 0.05), gp + Vector3(0, 0.3, 0), Vector2.RIGHT))
	DevKit.plaque(mb, labels, mats, gp + Vector3(3.0, 0, -0.5), north, "GLASS",
		"Breaks when hit; back after 2 min, once nobody is near", 3.0, 1.0)

	DevKit.label(labels, at.call(-half.x + 2.0, -half.y - 2.0) + Vector3(0, 4.0, 0), "MUSEU", 128, 0.012,
		DevKit.yaw_facing(Vector2(-1, -0.3)), false, Color(1.0, 0.85, 0.35))
	GymBuilder._pads(mb, root, mats, map, at.call(-half.x + 12.0, half.y - 10.0), "museum")

	var mi := MeshInstance3D.new()
	mi.name = "MuseumMesh"
	DevKit.check_signs(mb, root, "museum")
	mi.mesh = mb.commit()
	mi.visibility_range_end = 600.0
	root.add_child(mi)
	root.add_child(mb.make_collision_body("MuseumCollision"))
	print("[bake] museum built")
	return root


# ------------------------------------------------------------------ exhibits --

static func _body_rules(mb: MeshBuilder, parent: Node, labels: Node, mats: Dictionary, g: Vector3, face: Vector2) -> void:
	var P: Player = (load("res://scripts/player/player.gd") as GDScript).new()
	for e in [[P.stand_height, "standing"], [P.crouch_height, "crouched / rolling"]]:
		var h: float = e[0]
		var cap := MeshInstance3D.new()
		var cm := CapsuleMesh.new()
		cm.radius = P.radius
		cm.height = h
		cap.mesh = cm
		cap.material_override = mats.dev_ghost
		cap.position = g + Vector3(-1.0 if h > 1.5 else 1.0, h * 0.5, 0)
		parent.add_child(cap)
		DevKit.label(labels, cap.position + Vector3(0, h * 0.5 + 0.3, 0), "%.2f m\n%s" % [h, e[1]], 36, 0.005, 0.0, true)
	DevKit.plaque(mb, labels, mats, g + Vector3(3.6, 0, -1.0), face, "THE PLAYER", "%.1f m tall, %.1f m crouched" % [P.stand_height, P.crouch_height], 2.8, 1.1)
	P.free()


static func _boat(mb: MeshBuilder, parent: Node, labels: Node, mats: Dictionary, g: Vector3, face: Vector2) -> void:
	LandmarkBuilder._box(mb, mats.dev_grey, g, Vector3(5.0, 0.6, 7.0), Vector2.RIGHT, true)
	LandmarkBuilder._box(mb, mats.water, g + Vector3(0, 0.6, 0), Vector3(4.6, 0.02, 6.6), Vector2.RIGHT, false)
	var bob := BoatBob.new()
	bob.position = g + Vector3(0, 0.65, 0)
	var mi := MeshInstance3D.new()
	mi.mesh = PortBuilder.boat_mesh(mats, Color(0.12, 0.35, 0.62), Color(0.95, 0.85, 0.2), true)
	bob.add_child(mi)
	parent.add_child(bob)
	DevKit.plaque(mb, labels, mats, g + Vector3(4.2, 0, -1.0), face, "BOATS BOB", "No physics, just waves", 2.8, 1.1)


static func _fish_column(mb: MeshBuilder, parent: Node, labels: Node, mats: Dictionary, g: Vector3, face: Vector2) -> void:
	var glass := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 2.2
	cyl.bottom_radius = 2.2
	cyl.height = 3.0
	glass.mesh = cyl
	glass.material_override = mats.aquarium_glass
	glass.position = g + Vector3(0, 1.8, 0)
	parent.add_child(glass)
	LandmarkBuilder._prism(mb, mats.dev_grey, g, 2.4, 2.4, 0.3, 16, 0.0, true)
	LandmarkBuilder._prism(mb, mats.sand, g + Vector3(0, 0.3, 0), 2.2, 2.2, 0.02, 16, 0.0, false)
	var xforms := []
	var custom := PackedFloat32Array()
	for i in 10:
		xforms.append(Transform3D(Basis().scaled(Vector3(1.5, 1.5, 1.5)), g + Vector3(0, 1.4 + 0.15 * (i % 5), 0)))
		custom.append_array([0.8 + 0.08 * i, 0.9, i * 0.6, 0.35])
	var fish := VegetationBuilder._multimesh("MuseumFish", UnderwaterBuilder._fish_mesh(mats.fish), xforms, 90.0, false)
	fish.custom = custom
	fish.extra_cull_margin = 3.0
	parent.add_child(fish)
	for k in 5:
		var a := TAU * k / 5.0
		ZooBuilder._mesh(parent, UnderwaterBuilder._kelp_mesh(mats.kelp, 2.2), g + Vector3(cos(a) * 1.5, 0.3, sin(a) * 1.5), "kelp")
	DevKit.plaque(mb, labels, mats, g + Vector3(4.0, 0, -1.0), face, "FISH TANK", "Swims on the GPU", 2.8, 1.1)


## Three little houses of one, two and three storeys in their palette groups: the wall
## texture is picked by height (warm low, cool tall) and by neighbourhood.
static func _palettes(mb: MeshBuilder, labels: Node, mats: Dictionary, map: MapData, g: Vector3, face: Vector2) -> void:
	if not mats.has("wall_by"):
		return
	for k in 3:
		var group: Array = BuildingBuilder.BY_HEIGHT[k]
		for j in mini(group.size(), 3):
			var cx := g.x - 4.0 + k * 4.0
			var cz := g.z - 1.2 + j * 1.4
			var fp := PackedVector2Array([Vector2(cx - 0.6, cz - 0.5), Vector2(cx + 0.6, cz - 0.5), Vector2(cx + 0.6, cz + 0.5), Vector2(cx - 0.6, cz + 0.5)])
			var h := (k + 1) * 0.9
			BuildingBuilder._prism(mb, fp, g.y, g.y + h, 0.08, mats.wall_by[group[j]], mats.roof, [],
				mats.band_by[group[j]], g.y + 0.3)
		DevKit.label(labels, Vector3(g.x - 4.0 + k * 4.0, g.y + (k + 1) * 0.9 + 0.6, g.z - 1.8),
			["1 storey", "2 storeys", "3+ storeys"][k], 36, 0.005, DevKit.yaw_facing(face))
	DevKit.plaque(mb, labels, mats, g + Vector3(0, 0, -3.5), face, "WALL COLOURS",
		"Warm for low houses, cool for tall ones; each neighbourhood picks its own", 4.4, 1.1)


## A toy car going round a little ring road on a table, and how traffic works.
static func _traffic(mb: MeshBuilder, live: Node, labels: Node, mats: Dictionary, g: Vector3, face: Vector2) -> void:
	var top := DevKit.plinth(mb, mats, g, Vector2(4.4, 4.4), 0.9)
	const R := 1.5
	# the ring road: asphalt ring with a dashed centre line
	const SEG := 32
	for i in SEG:
		var a0 := TAU * i / SEG
		var a1 := TAU * (i + 1) / SEG
		var d0 := Vector3(cos(a0), 0, sin(a0))
		var d1 := Vector3(cos(a1), 0, sin(a1))
		var y := top + Vector3.UP * 0.01
		mb.add_quad(mats.road, y + d0 * (R - 0.3), y + d1 * (R - 0.3), y + d1 * (R + 0.3), y + d0 * (R + 0.3), Vector3.UP)
		if i % 2 == 0:
			mb.add_quad(mats.line, y + d0 * (R - 0.02) + Vector3.UP * 0.005, y + d1 * (R - 0.02) + Vector3.UP * 0.005,
				y + d1 * (R + 0.02) + Vector3.UP * 0.005, y + d0 * (R + 0.02) + Vector3.UP * 0.005, Vector3.UP)
	var spin := Spinner.new()
	spin.name = "ToyTraffic"
	spin.speed = 0.5
	spin.range_end = 80.0
	spin.position = top + Vector3.UP * 0.01
	live.add_child(spin)
	var holder := Node3D.new()
	holder.position = Vector3(R + 0.15, 0, 0)
	holder.scale = Vector3.ONE * 0.12
	spin.add_child(holder)
	ZooBuilder._vehicle_copy(holder, "nakato_aluguer", Vector3.ZERO)
	DevKit.plaque(mb, labels, mats, g + Vector3(0, 0, -3.2), face, "TRAFFIC",
		"Cars follow the road graph, keep right, slow for bends, wait behind you and overtake", 4.4, 1.1)


static func _alley_rule(mb: MeshBuilder, labels: Node, mats: Dictionary, g: Vector3, face: Vector2) -> void:
	for e in [[0.0, 3.0, true], [9.0, 6.0, false]]:
		var x0: float = g.x + e[0]
		var gap: float = e[1]
		var w: Material = mats.walls[1]
		for s: float in [0.0, 1.0]:
			var cx := x0 + s * (3.0 + gap)
			var fp := PackedVector2Array([Vector2(cx - 1.5, g.z - 2.5), Vector2(cx + 1.5, g.z - 2.5), Vector2(cx + 1.5, g.z + 2.5), Vector2(cx - 1.5, g.z + 2.5)])
			BuildingBuilder._building(mb, {"footprint": fp, "base": g.y, "top_ground": g.y, "height": 6.0, "storeys": 2, "parapet": 0.5,
				"upper_height": 0.0, "roof": []}, w, mats.roof, [])
		if e[2]:
			WallBuilder._alley(mb, {"a": Vector2(x0 + 1.4, g.z - 2.3), "b": Vector2(x0 + 1.6 + gap, g.z - 2.3), "base": g.y, "height": 3.7, "door": false}, mats)
		DevKit.label(labels, Vector3(x0 + 1.5 + gap * 0.5, g.y + 4.4, g.z - 2.6), "gap %.0f m: %s" % [gap, "walled" if e[2] else "open (it's a lane)"], 36, 0.005, DevKit.yaw_facing(face))
	DevKit.plaque(mb, labels, mats, Vector3(g.x + 6.0, g.y, g.z - 4.5), face, "ALLEY WALLS", "Gaps under 4.5 m get walled", 3.2, 1.1)


static func _culling(mb: MeshBuilder, parent: Node, labels: Node, mats: Dictionary, g: Vector3, face: Vector2) -> void:
	var k := 0
	for r: float in [15.0, 30.0, 45.0, 60.0]:
		var p := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.6, 2.0, 0.6)
		p.mesh = bm
		p.material_override = mats.dev_orange
		p.position = g + Vector3(-4.5 + k * 1.5, 1.0, -1.0)
		p.visibility_range_end = r
		parent.add_child(p)
		DevKit.label(labels, p.position + Vector3(0, 1.4, 0), "%.0f m" % r, 32, 0.005, 0.0, true).visibility_range_end = 200.0
		k += 1
	# an occluder wall hiding a crowd of spheres behind it
	LandmarkBuilder._box(mb, mats.dev_panel, g + Vector3(3.0, 0, 0), Vector3(5.0, 3.5, 0.3), Vector2.RIGHT, true)
	var oc := BoxOccluder3D.new()
	oc.size = Vector3(4.8, 3.3, 0.1)
	var oi := OccluderInstance3D.new()
	oi.occluder = oc
	oi.position = g + Vector3(3.0, 1.75, 0)
	parent.add_child(oi)
	var sphere := SphereMesh.new()
	sphere.radius = 0.3
	sphere.height = 0.6
	for i in 12:
		var s := MeshInstance3D.new()
		s.mesh = sphere
		s.material_override = mats.dev_green
		s.position = g + Vector3(1.2 + (i % 4) * 1.2, 0.4 + (i / 4) * 0.9, 1.2)
		parent.add_child(s)
	DevKit.plaque(mb, labels, mats, g + Vector3(0, 0, -4.0), face, "CULLING", "Walk away: posts vanish. The wall hides the balls.", 3.6, 1.2)


## The whole map on a table (1:60, or smaller if the room is too small): terrain (8 m grid, flat shaded), every building as a
## white block, roads as dark strips and the sea as a flat sheet. g: floor point under the
## table's centre.
static func _model(mb: MeshBuilder, labels: Node, mats: Dictionary, map: MapData, g: Vector3, s := MODEL_SCALE) -> void:
	var mid := map.origin + map.size * 0.5
	var w := map.size * s
	var top := g.y + 0.8
	LandmarkBuilder._box(mb, mats.dev_grey, g, Vector3(w.x + 1.0, 0.8, w.y + 1.0), Vector2.RIGHT, true)
	# a low rim all round the table, so the sea has a shore to lap against and nobody walks in
	for e: Array in [[Vector3(0, 0, -(w.y + 0.8) * 0.5), Vector3(w.x + 1.0, 0.25, 0.2)], [Vector3(0, 0, (w.y + 0.8) * 0.5), Vector3(w.x + 1.0, 0.25, 0.2)],
			[Vector3(-(w.x + 0.8) * 0.5, 0, 0), Vector3(0.2, 0.25, w.y + 0.6)], [Vector3((w.x + 0.8) * 0.5, 0, 0), Vector3(0.2, 0.25, w.y + 0.6)]]:
		LandmarkBuilder._box(mb, mats.dev_grey, g + e[0] + Vector3(0, 0.8, 0), e[1], Vector2.RIGHT, true)
	var lo := map.sea_level - 8.0
	var to_model := func(x: float, z: float, h: float) -> Vector3:
		return Vector3(g.x + (x - mid.x) * s, top + 0.02 + (maxf(h, lo) - lo) * s * MODEL_VEX, g.z + (z - mid.y) * s)
	# terrain: a 16 m grid (27 cm on the table) with smooth normals, so neighbouring triangles
	# share their corners
	var k := 8
	var vnorm := func(c: int, r: int) -> Vector3:
		var dx := (map.h(c + k, r) - map.h(c - k, r)) * MODEL_VEX
		var dz := (map.h(c, r + k) - map.h(c, r - k)) * MODEL_VEX
		return Vector3(-dx, 4.0 * k * map.step, -dz).normalized()
	for r in range(0, map.rows - 1, k):
		var r2 := mini(r + k, map.rows - 1)
		for c in range(0, map.cols - 1, k):
			var c2 := mini(c + k, map.cols - 1)
			var hs := [map.h(c, r), map.h(c2, r), map.h(c2, r2), map.h(c, r2)]
			if hs.max() < map.sea_level - 1.0:
				continue
			var x0 := map.origin.x + c * map.step
			var x1 := map.origin.x + c2 * map.step
			var z0 := map.origin.y + r * map.step
			var z1 := map.origin.y + r2 * map.step
			var a: Vector3 = to_model.call(x0, z0, hs[0])
			var b: Vector3 = to_model.call(x1, z0, hs[1])
			var cc: Vector3 = to_model.call(x1, z1, hs[2])
			var d: Vector3 = to_model.call(x0, z1, hs[3])
			var na: Vector3 = vnorm.call(c, r)
			var nb: Vector3 = vnorm.call(c2, r)
			var nc: Vector3 = vnorm.call(c2, r2)
			var nd: Vector3 = vnorm.call(c, r2)
			mb.add_tri(mats.model_ground, a, b, cc, Vector3.UP, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, false, na, nb, nc)
			mb.add_tri(mats.model_ground, a, cc, d, Vector3.UP, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, false, na, nc, nd)
	# sea
	var sy: float = to_model.call(0.0, 0.0, map.sea_level).y
	mb.add_quad(mats.water, Vector3(g.x - w.x * 0.5, sy, g.z - w.y * 0.5), Vector3(g.x + w.x * 0.5, sy, g.z - w.y * 0.5),
		Vector3(g.x + w.x * 0.5, sy, g.z + w.y * 0.5), Vector3(g.x - w.x * 0.5, sy, g.z + w.y * 0.5), Vector3.UP)
	# roads
	for rd in map.roads:
		var pts: PackedVector3Array = rd.points
		var hw := maxf(float(rd.width) * s * 0.5, 0.03)
		for i in pts.size() - 1:
			var p: Vector3 = to_model.call(pts[i].x, pts[i].z, map.height_at(pts[i].x, pts[i].z))
			var q: Vector3 = to_model.call(pts[i + 1].x, pts[i + 1].z, map.height_at(pts[i + 1].x, pts[i + 1].z))
			var dir := Vector3(q.x - p.x, 0, q.z - p.z)
			if dir.length() < 0.001:
				continue
			var side := Vector3(-dir.z, 0, dir.x).normalized() * hw
			var up := Vector3(0, 0.015, 0)
			mb.add_quad(mats.model_road, p - side + up, p + side + up, q + side + up, q - side + up, Vector3.UP)
	# buildings
	for bld in map.buildings:
		var fp: PackedVector2Array = bld.footprint
		var y0: float = to_model.call(0.0, 0.0, bld.base).y - 0.02
		var y1: float = to_model.call(0.0, 0.0, bld.top_ground).y + float(bld.height) * s * MODEL_VEX
		var mfp := PackedVector2Array()
		for p in fp:
			mfp.append(Vector2(g.x + (p.x - mid.x) * s, g.z + (p.y - mid.y) * s))
		var ccw := BuildingBuilder._signed_area(mfp) > 0.0
		for i in mfp.size():
			var a := mfp[i]
			var b := mfp[(i + 1) % mfp.size()]
			var e := b - a
			if e.length() < 0.001:
				continue
			var n2 := Vector2(e.y, -e.x) if ccw else Vector2(-e.y, e.x)
			mb.add_quad(mats.dev_plinth, Vector3(a.x, y1, a.y), Vector3(b.x, y1, b.y), Vector3(b.x, y0, b.y), Vector3(a.x, y0, a.y),
				Vector3(n2.x, 0, n2.y).normalized())
		var tri := Geometry2D.triangulate_polygon(mfp)
		if tri.is_empty():
			var hull := Geometry2D.convex_hull(mfp)
			hull.remove_at(hull.size() - 1)
			mfp = hull
			tri = Geometry2D.triangulate_polygon(mfp)
		for t in range(0, tri.size(), 3):
			mb.add_tri(mats.dev_plinth, Vector3(mfp[tri[t]].x, y1, mfp[tri[t]].y), Vector3(mfp[tri[t + 1]].x, y1, mfp[tri[t + 1]].y),
				Vector3(mfp[tri[t + 2]].x, y1, mfp[tri[t + 2]].y), Vector3.UP)
	DevKit.label(labels, Vector3(g.x, top + 0.45, g.z + w.y * 0.5 + 0.75), "ESPARGOS  1:%d" % roundi(1.0 / s), 64, 0.008)
	_vehicle_pins(mb, mats, map, to_model)


## Where the vehicles are parked (VehicleSpawns): a pin in the model's colour per spot, a
## little block turned the way the vehicle faces (no legend: the colours are the models').
const PIN_MATS := {"nakato_aluguer": "dev_white", "nakato_hilo": "dev_red", "duna_cruiser": "dev_green",
	"nakato_dynamo": "dev_blue", "brutus_monstro": "dev_orange", "ventania_450": "dev_yellow",
	"ferrarghini": "dev_purple"}
const PIN_COLORS := {"dev_white": Color(0.95, 0.95, 0.95), "dev_red": Color(0.95, 0.3, 0.25), "dev_green": Color(0.4, 0.85, 0.4),
	"dev_blue": Color(0.35, 0.6, 1.0), "dev_orange": Color(1.0, 0.65, 0.2), "dev_yellow": Color(1.0, 0.9, 0.25),
	"dev_purple": Color(0.7, 0.4, 0.95)}


static func _vehicle_pins(mb: MeshBuilder, mats: Dictionary, map: MapData, to_model: Callable) -> void:
	var spawns: Array = map.get_meta("vehicle_spawns", [])
	if spawns.is_empty():
		return
	for v in spawns:
		var p: Vector3 = v.pos
		var at: Vector3 = to_model.call(p.x, p.z, p.y)
		var mat: Material = mats.get(PIN_MATS.get(v.id, "dev_red"), mats.dev_red)
		var yaw: float = v.yaw
		var fwd := Vector2(-sin(yaw), -cos(yaw))
		var right := Vector2(fwd.y, -fwd.x)
		LandmarkBuilder._box(mb, mat, at, Vector3(0.14, 0.06, 0.3), Vector2(right.x, right.y), false)
		LandmarkBuilder._box(mb, mats.dev_panel, at + Vector3(0, 0.06, 0), Vector3(0.025, 0.7, 0.025), Vector2.RIGHT, false)
		LandmarkBuilder._box(mb, mat, at + Vector3(0, 0.76, 0), Vector3(0.16, 0.16, 0.16), Vector2.RIGHT, false)
