class_name RangeBuilder
extends RefCounted
## Ilhéu da Carreira de Tiro: the shooting range islet (no bridge; the teleport pads link it to
## town and the other islets). Shooting goes towards -x:
##   - the firing line near the east end: a counter with booth dividers under a red steel
##     canopy, eight 3.5 m lanes, the lane numbers on the counter
##   - paper bullseye targets on posts at 10, 25, 50 and 75 m (two lanes each), with a steel
##     popper beside each that a hit knocks over and that stands itself back up (RangePopper)
##   - an earth berm behind the targets
##   - a throwing pit to the north with stacks of crates (loose: grenades scatter them)
##   - behind the firing line, a pickup of every weapon plus health and armour, back after 3 s
## Distances are measured from the counter and written on signs along the lanes.

const LANES := 8
const LANE_W := 3.5
const DISTANCES := [10.0, 25.0, 50.0, 75.0]
const BACK := 18.0               # firing line, this far in from the east edge of the flat
const LANE_V0 := -10.0           # first lane edge (v = z offset from the centre)
const PICKUP_RESPAWN := 3.0
const RED := Color(0.78, 0.18, 0.12)


static func build(map: MapData, mats: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "ShootingRange"
	var isl := map.island("range")
	if isl.is_empty():
		return root
	var mb := MeshBuilder.new()
	var y: float = isl.plateau
	var c: Vector2 = isl.center
	var half := map.island_flat_half(isl)
	var labels := Node3D.new()
	labels.name = "Labels"
	root.add_child(labels)
	var at := func(u: float, v: float, h := 0.0) -> Vector3: return Vector3(c.x + u, y + h, c.y + v)
	var m := _mats(mats)
	var fl := half.x - BACK                                  # u of the firing line
	var v1 := LANE_V0 + LANES * LANE_W

	# --- ground: concrete behind the line, compacted sand downrange -------------------------
	_slab(mb, m.concrete, at.call(fl - 1.0, -half.y + 1.0, 0.03), at.call(half.x - 1.0, half.y - 1.0, 0.03))
	_slab(mb, m.sand, at.call(-half.x + 1.0, LANE_V0 - 0.5, 0.02), at.call(fl - 1.0, v1 + 0.5, 0.02))
	for i in LANES + 1:
		var v := LANE_V0 + i * LANE_W
		_slab(mb, mats.dev_white, at.call(-half.x + 4.0, v - 0.05, 0.035), at.call(fl - 1.0, v + 0.05, 0.035))
	# distance lines across the lanes, with signs
	for d: float in DISTANCES:
		var u: float = fl - d
		_slab(mb, mats.dev_white, at.call(u - 0.08, LANE_V0, 0.036), at.call(u + 0.08, v1, 0.036))
		DevKit.label(labels, at.call(u, LANE_V0 - 1.2, 1.6), "%d m" % int(d), 96, 0.01, PI / 2.0, false, Color(1.0, 0.9, 0.5))

	# --- the firing line: counter, dividers, canopy ----------------------------------------
	LandmarkBuilder._box(mb, m.wood, at.call(fl, (LANE_V0 + v1) * 0.5), Vector3(0.6, 1.05, v1 - LANE_V0), Vector2(1, 0), true)
	for i in LANES + 1:
		var v := LANE_V0 + i * LANE_W
		LandmarkBuilder._box(mb, m.panel, at.call(fl + 1.0, v), Vector3(2.2, 2.2, 0.08), Vector2(1, 0), true)
	for i in LANES:
		var v := LANE_V0 + (i + 0.5) * LANE_W
		DevKit.label(labels, at.call(fl - 0.32, v, 0.75), str(i + 1), 72, 0.008, PI / 2.0, false, Color(1, 1, 1))
	# canopy on posts
	for v: float in [LANE_V0 - 0.5, (LANE_V0 + v1) * 0.5, v1 + 0.5]:
		for u: float in [fl - 0.6, fl + 4.6]:
			LandmarkBuilder._box(mb, m.steel, at.call(u, v), Vector3(0.2, 3.2, 0.2), Vector2(1, 0), true)
	LandmarkBuilder._box(mb, m.steel, at.call(fl + 2.0, (LANE_V0 + v1) * 0.5, 3.2), Vector3(6.0, 0.18, v1 - LANE_V0 + 2.0), Vector2(1, 0), true)

	# --- targets and poppers -----------------------------------------------------------------
	var tex := _bullseye()
	for i in LANES:
		var d: float = DISTANCES[i / 2]
		var v := LANE_V0 + (i + 0.5) * LANE_W
		var u: float = fl - d
		_paper_target(root, mb, m, at.call(u, v - 0.4), tex)
		var pop := RangePopper.make(m.popper)
		pop.name = "Popper_%d" % (i + 1)
		root.add_child(pop)
		pop.position = at.call(u + 0.6, v + 0.9, 0.0)
		LandmarkBuilder._box(mb, m.steel, at.call(u + 0.6, v + 0.9), Vector3(0.5, 0.12, 0.3), Vector2(1, 0), true)

	# --- the berm --------------------------------------------------------------------------
	var bu := -half.x + 2.5
	LandmarkBuilder._box(mb, m.berm, at.call(bu, (LANE_V0 + v1) * 0.5, -0.2), Vector3(4.0, 4.5, v1 - LANE_V0 + 6.0), Vector2(1, 0), true)
	LandmarkBuilder._box(mb, m.berm, at.call(bu + 2.6, (LANE_V0 + v1) * 0.5, -0.2), Vector3(2.0, 2.6, v1 - LANE_V0 + 4.0), Vector2(1, 0), true)

	# --- throwing pit: sandbag line, stacks of crates downrange ------------------------------
	var tv0 := -half.y + 3.0
	var tv1 := LANE_V0 - 2.5
	for k in 6:
		var v := lerpf(tv0, tv1, (k + 0.5) / 6.0)
		LandmarkBuilder._box(mb, m.sandbag, at.call(fl - 0.2, v), Vector3(0.7, 0.8, (tv1 - tv0) / 6.0 - 0.1), Vector2(1, 0), true)
	DevKit.label(labels, at.call(fl - 0.6, (tv0 + tv1) * 0.5, 1.6), "GRANADAS  ·  MOLOTOVS", 72, 0.008, PI / 2.0, false, Color(1.0, 0.7, 0.3))
	var crates := Node3D.new()
	crates.name = "Crates"
	root.add_child(crates)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7311
	for d: float in [14.0, 24.0, 34.0]:
		var v := lerpf(tv0, tv1, rng.randf_range(0.3, 0.7))
		for k in 5:
			var b := _crate(mats.crate)
			b.name = "Crate_%d_%d" % [int(d), k]
			crates.add_child(b)
			var row: Vector3 = [Vector3(0, 0, -0.62), Vector3(0, 0, 0), Vector3(0, 0, 0.62), Vector3(0, 0.6, -0.31), Vector3(0, 0.6, 0.31)][k]
			b.position = at.call(fl - d, v) + row + Vector3(0, 0.3, 0)

	# --- way in: title, pads -----------------------------------------------------------------
	DevKit.label(labels, at.call(half.x - 3.0, 4.0, 4.6), "CARREIRA DE TIRO  ·  SHOOTING RANGE", 128, 0.012, PI / 2.0, false, Color(1.0, 0.85, 0.35))
	DevKit.plaque(mb, labels, mats, at.call(half.x - 6.0, -6.0), Vector2(-1, 0), "SHOOTING RANGE",
		"Every weapon is here (back in 3 s).\nRMB aim · LMB shoot · R reload\nShift other shoulder · Wheel sniper zoom", 3.6, 2.0)
	GymBuilder._pads(mb, root, mats, map, at.call(half.x - 4.0, half.y - 8.0), "range")

	var mi := MeshInstance3D.new()
	mi.name = "RangeMesh"
	mi.mesh = mb.commit()
	mi.visibility_range_end = 600.0
	root.add_child(mi)
	root.add_child(mb.make_collision_body("RangeCollision"))
	print("[bake] shooting range: %d lanes, targets at %s m" % [LANES, str(DISTANCES)])
	return root


## The pickups behind the firing line: every weapon, health and armour. [{kind, pos, respawn}]
static func pickup_spots(map: MapData) -> Array:
	var isl := map.island("range")
	if isl.is_empty():
		return []
	var c: Vector2 = isl.center
	var half := map.island_flat_half(isl)
	var y: float = isl.plateau
	var u := half.x - BACK + 5.0
	var kinds := []
	for id: String in WeaponCatalog.ordered():
		if WeaponCatalog.is_held(id):
			kinds.append(id)
	kinds += ["health", "armor"]
	var out := []
	for k in kinds.size():
		var v := LANE_V0 + 1.0 + k * 2.2
		out.append({"kind": kinds[k], "pos": Vector3(c.x + u, y + 0.05, c.y + v), "respawn": PICKUP_RESPAWN})
	return out


static func _slab(mb: MeshBuilder, mat: Material, a: Vector3, b: Vector3) -> void:
	var y := a.y
	mb.add_quad(mat, Vector3(a.x, y, a.z), Vector3(b.x, y, a.z), Vector3(b.x, y, b.z), Vector3(a.x, y, b.z), Vector3.UP)


## A paper target on two posts: a board facing the firing line (+x), the bullseye on it. Static
## (bullets leave holes in it).
static func _paper_target(root: Node3D, mb: MeshBuilder, m: Dictionary, ground: Vector3, tex: Texture2D) -> void:
	for s: float in [-0.45, 0.45]:
		LandmarkBuilder._box(mb, m.wood, ground + Vector3(0, 0, s), Vector3(0.08, 1.3, 0.08), Vector2(1, 0), true)
	LandmarkBuilder._box(mb, m.wood, ground + Vector3(-0.03, 1.0, 0), Vector3(0.04, 1.1, 1.0), Vector2(1, 0), true)
	var q := MeshInstance3D.new()
	q.name = "Target"
	var pm := QuadMesh.new()
	pm.size = Vector2(0.9, 1.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.roughness = 1.0
	pm.material = mat
	q.mesh = pm
	root.add_child(q)
	q.transform = Transform3D(Basis(Vector3.UP, PI / 2.0), ground + Vector3(0.0, 1.55, 0))


## A loose wooden crate (props layer: bullets and blasts push it about).
static func _crate(mat: Material) -> RigidBody3D:
	var b := RigidBody3D.new()
	b.collision_layer = 8
	b.collision_mask = 1 | 4 | 8 | 16
	b.mass = 12.0
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(0.6, 0.6, 0.6)
	cs.shape = sh
	b.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sh.size
	bm.material = mat
	mi.mesh = bm
	b.add_child(mi)
	b.can_sleep = true
	b.sleeping = true
	return b


## A paper bullseye: white with black rings and a black middle, the score numbers left out.
static func _bullseye() -> ImageTexture:
	var n := 128
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	for yy in n:
		for xx in n:
			var p := Vector2((xx + 0.5) / n - 0.5, (yy + 0.5) / n - 0.55) * Vector2(0.9, 1.0) * 2.0
			var r := p.length()
			var col := Color(0.93, 0.91, 0.84)
			if r < 0.82:
				var on_line := fmod(r, 0.1) < 0.012          # a thin line every ring
				if r < 0.4:
					col = Color(0.93, 0.91, 0.84) if on_line else Color(0.08, 0.08, 0.08)
				elif on_line:
					col = Color(0.08, 0.08, 0.08)
			if r < 0.05:
				col = Color(0.85, 0.12, 0.1)
			img.set_pixel(xx, yy, col)
	return ImageTexture.create_from_image(img)


static func _mats(mats: Dictionary) -> Dictionary:
	var out := {}
	var mk := func(col: Color, rough := 0.9, metal := 0.0) -> StandardMaterial3D:
		var mm := StandardMaterial3D.new()
		mm.albedo_color = col
		mm.roughness = rough
		mm.metallic = metal
		return mm
	out.concrete = mats.get("dev_grey", mk.call(Color(0.6, 0.6, 0.6)))
	out.sand = mk.call(Color(0.78, 0.68, 0.5))
	out.berm = mk.call(Color(0.62, 0.5, 0.36))
	out.wood = mk.call(Color(0.45, 0.3, 0.17), 0.8)
	out.panel = mk.call(Color(0.3, 0.32, 0.3), 0.85)
	out.steel = mk.call(RED, 0.6, 0.3)
	out.sandbag = mk.call(Color(0.6, 0.55, 0.4))
	out.popper = mk.call(Color(0.95, 0.95, 0.9), 0.5, 0.4)
	return out
