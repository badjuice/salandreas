class_name PalmIsletBuilder
extends RefCounted
## Ilhéu da Palmeira: a low sandbank off the dev islets with no bridge (swim, or ride a quad
## through the shallows). A ring of coconut palms, a striped lawn chair under a beach parasol,
## a little round table with a cocktail on it (glass, straw, paper umbrella, a slice of lime),
## a towel and some coconuts in the sand.

const SEED := 4417


static func build(map: MapData, mats: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "PalmIslet"
	var isl := map.island("palm")
	if isl.is_empty():
		return root
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var c: Vector2 = isl.center
	var r: Vector2 = isl.radii
	var g := func(p: Vector2) -> Vector3: return Vector3(p.x, map.height_at(p.x, p.y), p.y)
	var m := _mats()
	var mb := MeshBuilder.new()
	# --- palms: a loose ring, leaning out to sea, and one in the middle
	var palm_meshes := [VegetationBuilder.palm_mesh(6.5, 0.9, mats), VegetationBuilder.palm_mesh(8.0, 1.4, mats),
		VegetationBuilder.palm_mesh(5.0, 0.5, mats)]
	var body := StaticBody3D.new()
	body.name = "PalmIsletCollision"
	root.add_child(body)
	var spots := [c + Vector2(-2.5, -3.0)]
	for k in 6:
		var a := TAU * k / 6.0 + rng.randf_range(-0.3, 0.3)
		spots.append(c + Vector2(cos(a) * r.x, sin(a) * r.y) * rng.randf_range(0.4, 0.58))
	var n := 0
	for p: Vector2 in spots:
		var mi := MeshInstance3D.new()
		mi.name = "Palm%d" % n
		mi.mesh = palm_meshes[n % palm_meshes.size()]
		var out := (p - c).normalized() if p.distance_to(c) > 1.0 else Vector2(1, 0)
		# the meshes lean along +x: turn them to lean away from the middle
		mi.transform = Transform3D(Basis(Vector3.UP, -atan2(out.y, out.x)), g.call(p) - Vector3(0, 0.15, 0))
		mi.visibility_range_end = 700.0
		root.add_child(mi)
		var cs := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = 0.22
		cyl.height = 3.0
		cs.shape = cyl
		cs.position = g.call(p) + Vector3.UP * 1.5
		body.add_child(cs)
		n += 1
	# --- the spot: facing the open sea (south), a few metres off the middle
	var face := Vector2(0, 1)
	var right := Vector2(-face.y, face.x)
	var chair_at: Vector2 = c + Vector2(2.0, 1.5)
	_lounger(mb, m, g.call(chair_at), face)
	var table_at: Vector2 = chair_at + right * 1.0 + face * 0.4
	var top := _table(mb, m, g.call(table_at))
	_cocktail(mb, m, top + Vector3(0.08, 0, -0.05))
	_parasol(mb, m, g.call(chair_at - right * 0.9 - face * 0.3), 0.18)
	# towel spread on the sand beside it
	var tw: Vector2 = chair_at - right * 2.2 + face * 0.6
	var ty: float = map.height_at(tw.x, tw.y) + 0.03
	var tx := Vector3(right.x, 0, right.y) * 0.45
	var tz := Vector3(face.x, 0, face.y) * 0.85
	var tc := Vector3(tw.x, ty, tw.y)
	mb.add_quad(m.towel, tc - tx - tz, tc + tx - tz, tc + tx + tz, tc - tx + tz, Vector3.UP)
	# coconuts under the palms
	for k in 7:
		var p: Vector2 = spots[k % spots.size()] + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.6, 1.6)
		var sph := g.call(p) as Vector3
		LandmarkBuilder._prism(mb, mats.palm_trunk, sph, 0.1, 0.08, 0.16, 7, rng.randf(), false)
	# solid parts: chair, table
	var cb := StaticBody3D.new()
	cb.name = "FurnitureCollision"
	for spec: Array in [[chair_at, Vector3(0.7, 0.45, 1.9)], [table_at, Vector3(0.6, 0.6, 0.6)]]:
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = spec[1]
		shape.shape = box
		var at: Vector3 = g.call(spec[0])
		shape.transform = Transform3D(Basis(Vector3.UP, atan2(face.x, face.y)), at + Vector3.UP * (spec[1] as Vector3).y * 0.5)
		cb.add_child(shape)
	root.add_child(cb)
	var mesh := MeshInstance3D.new()
	mesh.name = "PalmIsletMesh"
	mesh.mesh = mb.commit()
	mesh.visibility_range_end = 400.0
	root.add_child(mesh)
	# where the chair is, for the tests and the minimap
	var mk := Marker3D.new()
	mk.name = "LawnChair"
	mk.position = g.call(chair_at)
	root.add_child(mk)
	print("[bake] palm islet: %d palms, lawn chair, table and a cocktail" % spots.size())
	return root


static func _mats() -> Dictionary:
	var mk := func(col: Color, rough := 0.8, metal := 0.0, alpha := 1.0) -> StandardMaterial3D:
		var s := StandardMaterial3D.new()
		s.albedo_color = Color(col, alpha)
		s.roughness = rough
		s.metallic = metal
		s.cull_mode = BaseMaterial3D.CULL_DISABLED
		if alpha < 1.0:
			s.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		return s
	return {
		"frame": mk.call(Color(0.93, 0.93, 0.9), 0.35, 0.6),
		"stripe_a": mk.call(Color(0.12, 0.42, 0.78)),
		"stripe_b": mk.call(Color(0.96, 0.95, 0.9)),
		"wood": mk.call(Color(0.55, 0.36, 0.2), 0.6),
		"glass": mk.call(Color(0.85, 0.95, 1.0), 0.02, 0.0, 0.3),
		"drink": mk.call(Color(1.0, 0.45, 0.18), 0.2, 0.0, 0.85),
		"straw": mk.call(Color(0.95, 0.2, 0.45), 0.4),
		"paper": mk.call(Color(0.98, 0.3, 0.6), 0.9),
		"lime": mk.call(Color(0.5, 0.82, 0.2), 0.6),
		"parasol": mk.call(Color(0.95, 0.55, 0.1)),
		"towel": mk.call(Color(0.9, 0.25, 0.3)),
	}


## A sun lounger: white tube frame, striped fabric, back rest up. `at` is the ground under
## its middle, `face` where the person on it looks.
static func _lounger(mb: MeshBuilder, m: Dictionary, at: Vector3, face: Vector2) -> void:
	var F := Vector3(face.x, 0, face.y)
	var R := Vector3(-face.y, 0, face.x)
	const HW := 0.32
	const SEAT := 0.36
	var foot := at + F * 0.95
	var hinge := at - F * 0.25
	var head := hinge - F * 0.55 + Vector3.UP * 0.6
	for s: float in [-1.0, 1.0]:
		var o := R * HW * s
		AntennaBuilder.beam(mb, m.frame, foot + o + Vector3.UP * SEAT, hinge + o + Vector3.UP * SEAT, 0.035)
		AntennaBuilder.beam(mb, m.frame, hinge + o + Vector3.UP * SEAT, head + o + Vector3.UP * SEAT, 0.035)
		AntennaBuilder.beam(mb, m.frame, foot + o, foot + o + Vector3.UP * SEAT, 0.035)
		AntennaBuilder.beam(mb, m.frame, at - F * 0.55 + o, at - F * 0.55 + o + Vector3.UP * SEAT, 0.035)
		# arm rest
		AntennaBuilder.beam(mb, m.frame, hinge + o + Vector3.UP * (SEAT + 0.22) + F * 0.1, hinge + o + Vector3.UP * SEAT + F * 0.45, 0.03)
	# fabric in stripes across, seat then back
	var strips := 12
	for k in strips:
		var t0 := float(k) / strips
		var t1 := float(k + 1) / strips
		var pa: Vector3 = foot.lerp(hinge, t0 * 2.0) if t0 < 0.5 else hinge.lerp(head, t0 * 2.0 - 1.0)
		var pb: Vector3 = foot.lerp(hinge, t1 * 2.0) if t1 <= 0.5 else hinge.lerp(head, t1 * 2.0 - 1.0)
		pa += Vector3.UP * (SEAT + 0.01)
		pb += Vector3.UP * (SEAT + 0.01)
		var nrm := (pb - pa).cross(R).normalized()
		if nrm.y < 0.0:
			nrm = -nrm
		mb.add_quad(m.stripe_a if k % 2 == 0 else m.stripe_b, pa - R * HW, pa + R * HW, pb + R * HW, pb - R * HW, nrm)


## A small round wooden table on one leg; returns the middle of its top.
static func _table(mb: MeshBuilder, m: Dictionary, at: Vector3) -> Vector3:
	const H := 0.55
	LandmarkBuilder._prism(mb, m.wood, at, 0.22, 0.2, 0.04, 14, 0.0, false)
	AntennaBuilder.beam(mb, m.wood, at + Vector3.UP * 0.04, at + Vector3.UP * (H - 0.03), 0.06)
	LandmarkBuilder._prism(mb, m.wood, at + Vector3.UP * (H - 0.03), 0.3, 0.3, 0.03, 18, 0.0, false)
	return at + Vector3.UP * H


## A cocktail: stemmed glass, orange-pink drink, a straw, a paper umbrella and a lime slice.
static func _cocktail(mb: MeshBuilder, m: Dictionary, at: Vector3) -> void:
	LandmarkBuilder._prism(mb, m.glass, at, 0.035, 0.035, 0.006, 12, 0.0, false)
	AntennaBuilder.beam(mb, m.glass, at, at + Vector3.UP * 0.07, 0.008)
	var bowl := at + Vector3.UP * 0.07
	LandmarkBuilder._prism(mb, m.drink, bowl, 0.008, 0.042, 0.065, 12, 0.0, false)
	LandmarkBuilder._prism(mb, m.glass, bowl, 0.01, 0.05, 0.085, 12, 0.0, false)
	var rim := bowl + Vector3.UP * 0.085
	AntennaBuilder.beam(mb, m.straw, bowl + Vector3(0.0, 0.02, 0.005), rim + Vector3(0.03, 0.06, 0.01), 0.007)
	# paper umbrella on a stick
	var stick_top := rim + Vector3(-0.025, 0.07, -0.01)
	AntennaBuilder.beam(mb, m.wood, bowl + Vector3(-0.01, 0.03, 0), stick_top, 0.004)
	LandmarkBuilder._prism(mb, m.paper, stick_top - Vector3.UP * 0.018, 0.055, 0.0, 0.02, 8, 0.0, false)
	# lime slice on the rim
	LandmarkBuilder._prism(mb, m.lime, rim + Vector3(0.045, -0.02, 0), 0.022, 0.022, 0.006, 10, 0.0, false)


## A beach parasol, tilted `tilt` rad towards the chair.
static func _parasol(mb: MeshBuilder, m: Dictionary, at: Vector3, tilt: float) -> void:
	var top := at + Vector3(tilt, 2.2, 0)
	AntennaBuilder.beam(mb, m.frame, at - Vector3.UP * 0.3, top, 0.04)
	const SEG := 10
	var cone := top + Vector3.UP * 0.25
	for i in SEG:
		var a0 := TAU * i / SEG
		var a1 := TAU * (i + 1) / SEG
		var p0 := top + Vector3(cos(a0), -0.1, sin(a0)) * 1.2
		var p1 := top + Vector3(cos(a1), -0.1, sin(a1)) * 1.2
		mb.add_tri(m.parasol if i % 2 == 0 else m.stripe_b, cone, p0, p1, Vector3.UP)
