class_name PortBuilder
extends RefCounted
## Small fishing port on the east coast (tools/coast.py levels the ground and digs the basin):
## concrete apron with a quay wall, bollards and lamps, two wooden jetties with moored boats,
## rock breakwaters, and a boat yard (shed, boats on cradles, a slipway, crates and barrels).
## Boats float with BoatBob.

const DECK_W := 2.4
const JETTY_LEN := 20.0
const JETTIES := [-6.0, 12.0]     # jetty positions along the quay (m from the port centre)
const YARD_U := -22.0             # boat yard centre along the quay
const SEED := 77
const BOAT_COLORS := [
	[Color(0.10, 0.35, 0.75), Color(0.97, 0.85, 0.15)],
	[Color(0.85, 0.20, 0.12), Color(0.97, 0.97, 0.95)],
	[Color(0.97, 0.85, 0.20), Color(0.10, 0.45, 0.25)],
	[Color(0.12, 0.55, 0.35), Color(0.97, 0.97, 0.95)],
	[Color(0.96, 0.96, 0.94), Color(0.10, 0.35, 0.75)],
	[Color(0.10, 0.55, 0.75), Color(0.85, 0.20, 0.12)],
]


## Returns [port node, pier gaps for SeaBuilder]; an empty node when the map has no port.
static func build(map: MapData, mats: Dictionary) -> Array:
	var root := Node3D.new()
	root.name = "Port"
	if map.port.is_empty():
		return [root, []]
	var port := map.port
	var signs := Node3D.new()
	signs.name = "Signs"
	root.add_child(signs)
	var blips := Node3D.new()
	blips.name = "Blips"
	root.add_child(blips)
	var ctx := {"map": map, "m": mats, "chunks": {}, "signs": signs, "blips": blips, "panel_mats": {},
		"planar": {mats.quay: true}}
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var H: float = port.height
	var T: Vector2 = port.tangent
	var N: Vector2 = port.normal         # towards the sea
	var Q: Vector2 = port.quay_mid
	var at := func(u: float, v: float) -> Vector2: return Q + T * u + N * v   # v < 0: on the apron
	var mb := LandmarkBuilder._chunk(ctx, Q)

	# apron + quay wall + edge
	var inner: PackedVector2Array = port.inner
	var quay: PackedVector2Array = port.quay
	for j in quay.size() - 1:
		var a0 := inner[j]
		var a1 := inner[j + 1]
		var q0 := quay[j]
		var q1 := quay[j + 1]
		mb.add_quad(mats.quay, Vector3(a0.x, H + 0.04, a0.y), Vector3(a1.x, H + 0.04, a1.y),
			Vector3(q1.x, H + 0.04, q1.y), Vector3(q0.x, H + 0.04, q0.y), Vector3.UP)
		# the apron is solid on its own: the ground under its last metres drops to the port floor
		mb.add_collision_quad(Vector3(a0.x, H + 0.04, a0.y), Vector3(a1.x, H + 0.04, a1.y),
			Vector3(q1.x, H + 0.04, q1.y), Vector3(q0.x, H + 0.04, q0.y))
		var l := q0.distance_to(q1)
		var n3 := Vector3(N.x, 0, N.y)
		mb.add_quad(mats.quay_wall, Vector3(q0.x, H + 0.04, q0.y), Vector3(q1.x, H + 0.04, q1.y),
			Vector3(q1.x, -port.depth - 1.0, q1.y), Vector3(q0.x, -port.depth - 1.0, q0.y), n3,
			Vector2(0, 0), Vector2(l, 0), Vector2(l, H + port.depth), Vector2(0, H + port.depth), true)
		# painted edge
		var d := (q1 - q0).normalized()
		LandmarkBuilder._box(mb, mats.quay_edge, Vector3((q0.x + q1.x) * 0.5, H + 0.04, (q0.y + q1.y) * 0.5)
			- n3 * 0.25, Vector3(l + 0.02, 0.14, 0.5), d, false)
	# quay ends: wall faces down to the sea bed
	for j: int in [0, quay.size() - 1]:
		var a := inner[j]
		var q := quay[j]
		var side := (quay[j] - quay[1 if j == 0 else j - 1]).normalized()
		mb.add_quad(mats.quay_wall, Vector3(a.x, H + 0.04, a.y), Vector3(q.x, H + 0.04, q.y),
			Vector3(q.x, -port.depth - 1.0, q.y), Vector3(a.x, -port.depth - 1.0, a.y), Vector3(side.x, 0, side.y))
	# bollards and lamps along the quay
	var half: float = port.half_length
	var u := -half + 3.0
	while u < half - 2.0:
		var on_jetty := false
		for ju: float in JETTIES:
			on_jetty = on_jetty or absf(u - ju) < DECK_W
		if not on_jetty and absf(u - YARD_U) > 6.0:
			var p: Vector2 = at.call(u, -0.8)
			LandmarkBuilder._prism(mb, mats.bollard, Vector3(p.x, H, p.y), 0.2, 0.16, 0.55, 8, 0.0, true)
			LandmarkBuilder._prism(mb, mats.bollard, Vector3(p.x, H + 0.55, p.y), 0.26, 0.26, 0.08, 8, 0.0, false)
		u += 7.0
	for lu: float in [-half + 6.0, 3.0, half - 6.0]:
		var p: Vector2 = at.call(lu, -port.apron + 3.0)
		_lamp(mb, mats, Vector3(p.x, H, p.y), N)

	# jetties with moored boats
	var gaps := []
	var boats := Node3D.new()
	boats.name = "Boats"
	root.add_child(boats)
	var meshes := []
	for k in BOAT_COLORS.size():
		meshes.append(boat_mesh(mats, BOAT_COLORS[k][0], BOAT_COLORS[k][1], k % 2 == 0))
	var nb := 0
	for ju: float in JETTIES:
		var p0 := _on_line(quay, at.call(ju, 0.0))   # the quay follows the (slightly curved) coast
		_jetty(mb, mats, p0, N, T, H)
		gaps.append([p0, N, DECK_W * 0.5, JETTY_LEN])
		for side: float in [-1.0, 1.0]:
			for k in 2:
				if rng.randf() < 0.2:
					continue
				var v := 4.5 + k * 7.5 + rng.randf_range(-0.8, 0.8)
				var p: Vector2 = at.call(ju + side * (DECK_W * 0.5 + 1.25), v)
				var yaw := _yaw(N if rng.randf() < 0.5 else -N) + rng.randf_range(-0.08, 0.08)
				_float_boat(boats, meshes[nb % meshes.size()], p, yaw, nb)
				nb += 1
	# a few boats at anchor off the port
	for k in 3:
		var p: Vector2 = at.call(rng.randf_range(-half + 9.0, half - 9.0), JETTY_LEN + 10.0 + rng.randf_range(0, 14))
		_float_boat(boats, meshes[nb % meshes.size()], p, rng.randf() * TAU, nb)
		nb += 1

	# breakwaters at both ends of the quay
	for s: float in [-1.0, 1.0]:
		var base: Vector2 = at.call(s * (half + 2.0), 0.0)
		var dir := (N - T * s * 0.35).normalized()
		var dist := 0.0
		while dist < 26.0:
			var c := base + dir * dist + Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 1))
			var r := rng.randf_range(1.3, 2.2)
			var top := maxf(map.height_at(c.x, c.y), -port.depth - 1.0)
			LandmarkBuilder._prism(mb, mats.boulder, Vector3(c.x, top - 0.5, c.y), r, r * 0.55,
				maxf(1.2, H * 0.8 - top) + rng.randf_range(0.0, 0.6), 6, rng.randf() * TAU, false)
			dist += r * 1.2

	# boat yard: shed, slipway, boats on cradles, crates and barrels
	var shed_c: Vector2 = at.call(YARD_U - 3.0, -port.apron + 6.5)
	LandmarkBuilder._box(mb, mats.shed_wall, Vector3(shed_c.x, H, shed_c.y), Vector3(12.0, 4.6, 8.0), T, true)
	LandmarkBuilder._box(mb, mats.shed_roof, Vector3(shed_c.x, H + 4.6, shed_c.y), Vector3(12.6, 0.25, 8.6), T, false)
	var door: Vector2 = shed_c + N * 4.02
	LandmarkBuilder._box(mb, mats.shed_door, Vector3(door.x, H, door.y), Vector3(5.0, 3.6, 0.06), T, false)
	LandmarkBuilder._sign(ctx, shed_c - N * 4.0, H + 3.7, -N, "PORTO DE PESCA", "port", 64, 0.012, 10.5, 140.0)
	LandmarkBuilder._sign(ctx, door + N * 0.03, H + 4.15, N, "ESTALEIRO", "port", 48, 0.01, 5.0, 90.0)
	var slip0: Vector2 = at.call(YARD_U + 4.0, 0.0)
	_slipway(mb, mats, slip0, N, T, H, port.depth)
	# boats hauled out on cradles: lined up along the quay, in front of the shed and clear of the
	# slipway (they used to stand half inside the shed)
	var shed_front: float = -float(port.apron) + 6.5 + 4.0
	var yard_v: float = shed_front * 0.5
	for k in 2:
		var p: Vector2 = at.call(YARD_U - 6.5 + k * 6.8, yard_v)
		var yaw := _yaw(T) + rng.randf_range(-0.05, 0.05)
		_cradle_boat(root, mb, mats, meshes[(k + 2) % meshes.size()], p, H, yaw)
	for k in 9:
		var p: Vector2 = at.call(rng.randf_range(20.0, half - 3.0), rng.randf_range(-port.apron + 4.0, -3.0))
		if k % 3 == 0:
			LandmarkBuilder._prism(mb, mats.barrel, Vector3(p.x, H, p.y), 0.32, 0.32, 0.9, 10, 0.0, true)
		else:
			var s := rng.randf_range(0.6, 1.0)
			LandmarkBuilder._box(mb, mats.crate, Vector3(p.x, H, p.y), Vector3(s, s * 0.7, s), T.rotated(rng.randf()), true)
			if k % 4 == 1:
				LandmarkBuilder._box(mb, mats.crate, Vector3(p.x, H + s * 0.7, p.y), Vector3(s * 0.8, s * 0.6, s * 0.8),
					T.rotated(rng.randf()), true)

	var mk := Marker3D.new()
	mk.name = "Blip_port"
	var bc: Vector2 = port.center
	mk.position = Vector3(bc.x, H, bc.y)
	mk.set_meta("blip", "port")
	mk.set_meta("label", "Porto de Pesca")
	mk.add_to_group("map_blip", true)
	blips.add_child(mk)

	for key in ctx.chunks:
		var cmb: MeshBuilder = ctx.chunks[key]
		var mi := MeshInstance3D.new()
		mi.name = "Port_%d_%d" % [key.x, key.y]
		mi.mesh = cmb.commit()
		root.add_child(mi)
		var body := cmb.make_collision_body("Collision_%d_%d" % [key.x, key.y])
		if body:
			root.add_child(body)
	print("[bake] port: %d boats, %d jetties" % [nb + 3, JETTIES.size()])
	return [root, gaps]


static func _on_line(line: PackedVector2Array, p: Vector2) -> Vector2:
	var best := p
	var best_d := INF
	for i in line.size() - 1:
		var q := Geometry2D.get_closest_point_to_segment(p, line[i], line[i + 1])
		if q.distance_to(p) < best_d:
			best_d = q.distance_to(p)
			best = q
	return best


static func _yaw(dir: Vector2) -> float:
	return atan2(-dir.x, -dir.y)    # node -Z (boat bow) points along dir


static func _jetty(mb: MeshBuilder, mats: Dictionary, p0: Vector2, N: Vector2, T: Vector2, H: float) -> void:
	# the deck starts 1 m back on the apron (no gap at the quay edge) and sits 6 cm above it
	var mid := p0 + N * (JETTY_LEN - 1.0) * 0.5
	LandmarkBuilder._box(mb, mats.deck, Vector3(mid.x, H - 0.16, mid.y), Vector3(DECK_W, 0.26, JETTY_LEN + 1.0), T, true)
	var v := 1.5
	while v <= JETTY_LEN:
		for s: float in [-1.0, 1.0]:
			var p := p0 + N * v + T * s * (DECK_W * 0.5 - 0.15)
			LandmarkBuilder._prism(mb, mats.pile, Vector3(p.x, -4.0, p.y), 0.16, 0.16, H + 4.0 + 0.35, 6, 0.0, false)
		v += 3.7
	# rails (posts + top rail) on both sides and across the end; they also keep the player on it
	for s: float in [-1.0, 1.0]:
		var c := p0 + N * JETTY_LEN * 0.5 + T * s * (DECK_W * 0.5 - 0.05)
		LandmarkBuilder._box(mb, mats.pile, Vector3(c.x, H + 0.85, c.y), Vector3(0.1, 0.1, JETTY_LEN), T, false)
		mb.add_collision_quad(Vector3(c.x, H, c.y) - Vector3(N.x, 0, N.y) * JETTY_LEN * 0.5,
			Vector3(c.x, H, c.y) + Vector3(N.x, 0, N.y) * JETTY_LEN * 0.5,
			Vector3(c.x, H + 1.6, c.y) + Vector3(N.x, 0, N.y) * JETTY_LEN * 0.5,
			Vector3(c.x, H + 1.6, c.y) - Vector3(N.x, 0, N.y) * JETTY_LEN * 0.5)
	var e := p0 + N * (JETTY_LEN - 0.05)
	LandmarkBuilder._box(mb, mats.pile, Vector3(e.x, H + 0.85, e.y), Vector3(DECK_W, 0.1, 0.1), T, false)
	mb.add_collision_quad(Vector3(e.x, H, e.y) - Vector3(T.x, 0, T.y) * DECK_W * 0.5,
		Vector3(e.x, H, e.y) + Vector3(T.x, 0, T.y) * DECK_W * 0.5,
		Vector3(e.x, H + 1.6, e.y) + Vector3(T.x, 0, T.y) * DECK_W * 0.5,
		Vector3(e.x, H + 1.6, e.y) - Vector3(T.x, 0, T.y) * DECK_W * 0.5)
	var v2 := 2.5
	while v2 <= JETTY_LEN:
		for s: float in [-1.0, 1.0]:
			var p := p0 + N * v2 + T * s * (DECK_W * 0.5 - 0.05)
			LandmarkBuilder._box(mb, mats.pile, Vector3(p.x, H, p.y), Vector3(0.1, 0.9, 0.1), T, false)
		v2 += 2.5


static func _slipway(mb: MeshBuilder, mats: Dictionary, p0: Vector2, N: Vector2, T: Vector2, H: float, depth: float) -> void:
	const W := 5.0
	const L := 15.0
	var a := p0 - T * W * 0.5
	var b := p0 + T * W * 0.5
	var lo := -1.4
	var n := Vector3(N.x, (H - lo) / L, N.y).normalized()
	mb.add_quad(mats.quay, Vector3(a.x, H + 0.04, a.y), Vector3(b.x, H + 0.04, b.y),
		Vector3(b.x + N.x * L, lo, b.y + N.y * L), Vector3(a.x + N.x * L, lo, a.y + N.y * L), n)
	# walkable: up the ramp out of the water
	mb.add_collision_quad(Vector3(a.x, H + 0.04, a.y), Vector3(b.x, H + 0.04, b.y),
		Vector3(b.x + N.x * L, lo, b.y + N.y * L), Vector3(a.x + N.x * L, lo, a.y + N.y * L))
	for e: Vector2 in [a, b]:
		var s := (e - p0).normalized()
		mb.add_quad(mats.quay_wall, Vector3(e.x, H + 0.04, e.y), Vector3(e.x + N.x * L, lo, e.y + N.y * L),
			Vector3(e.x + N.x * L, -depth - 1.0, e.y + N.y * L), Vector3(e.x, -depth - 1.0, e.y), Vector3(s.x, 0, s.y))
	# rails of the slipway
	for s: float in [-1.2, 1.2]:
		var r0 := p0 + T * s
		var r1 := r0 + N * L
		mb.add_quad(mats.metal, Vector3(r0.x, H + 0.1, r0.y), Vector3(r0.x + T.x * 0.15, H + 0.1, r0.y + T.y * 0.15),
			Vector3(r1.x + T.x * 0.15, lo + 0.06, r1.y + T.y * 0.15), Vector3(r1.x, lo + 0.06, r1.y), n)


static func _lamp(mb: MeshBuilder, mats: Dictionary, base: Vector3, N: Vector2) -> void:
	LandmarkBuilder._prism(mb, mats.metal, base, 0.1, 0.07, 5.5, 6, 0.0, true)
	var arm := base + Vector3(N.x, 0, N.y) * 0.6 + Vector3.UP * 5.4
	LandmarkBuilder._box(mb, mats.metal, base + Vector3.UP * 5.4 + Vector3(N.x, 0, N.y) * 0.3,
		Vector3(0.08, 0.08, 0.7), Vector2(-N.y, N.x), false)
	LandmarkBuilder._box(mb, mats.lamp, arm - Vector3.UP * 0.12, Vector3(0.35, 0.12, 0.5), Vector2(-N.y, N.x), false)


static func _float_boat(parent: Node3D, mesh: Mesh, p: Vector2, yaw: float, k: int) -> void:
	var node := BoatBob.new()
	node.name = "Boat_%d" % k
	node.position = Vector3(p.x, -0.32, p.y)
	node.rotation.y = yaw
	node.phase = k * 1.7
	var mi := MeshInstance3D.new()
	mi.name = "Mesh"
	mi.mesh = mesh
	node.add_child(mi)
	node.add_child(boat_body(true))
	parent.add_child(node)


static func _cradle_boat(root: Node3D, mb: MeshBuilder, mats: Dictionary, mesh: Mesh, p: Vector2, H: float, yaw: float) -> void:
	var mi := MeshInstance3D.new()
	mi.name = "YardBoat_%d" % root.get_child_count()
	mi.mesh = mesh
	mi.position = Vector3(p.x, H + 0.55, p.y)
	mi.rotation = Vector3(0, yaw, 0.04)
	mi.add_child(boat_body(false))
	root.add_child(mi)
	var fwd := Vector2(-sin(yaw), -cos(yaw))
	for s: float in [-1.6, 0.0, 1.6]:
		var c := p + fwd * s
		LandmarkBuilder._box(mb, mats.pile, Vector3(c.x, H, c.y), Vector3(1.6, 0.55, 0.3), Vector2(fwd.y, -fwd.x), true)


## Collision for boat_mesh: floor boards, both sides, transom and a bow block, so the boat can be
## stood in and climbed into from the water (its gunwale is a ledge). Floating boats get an
## AnimatableBody3D that follows the bobbing.
static func boat_body(moving: bool) -> CollisionObject3D:
	var body: CollisionObject3D = AnimatableBody3D.new() if moving else StaticBody3D.new()
	body.name = "Collision"
	if body is AnimatableBody3D:
		(body as AnimatableBody3D).sync_to_physics = false
	body.collision_layer = 1
	body.collision_mask = 0
	var parts := [
		[Vector3(0, 0.22, 0.4), Vector3(1.35, 0.2, 4.6), 0.0],         # floor and keel
		[Vector3(0.86, 0.5, 0.3), Vector3(0.1, 0.72, 4.8), 0.06],       # starboard side
		[Vector3(-0.86, 0.5, 0.3), Vector3(0.1, 0.72, 4.8), -0.06],     # port side
		[Vector3(0, 0.5, 2.95), Vector3(1.6, 0.72, 0.1), 0.0],          # transom
		[Vector3(0, 0.55, -2.4), Vector3(0.9, 0.9, 1.1), 0.0],          # bow
	]
	for part: Array in parts:
		var cs := CollisionShape3D.new()
		var bx := BoxShape3D.new()
		bx.size = part[1]
		cs.shape = bx
		cs.position = part[0]
		cs.rotation.z = part[2]
		body.add_child(cs)
	return body


## Open fishing boat (~6 m): coloured hull with a contrasting gunwale band, white inside,
## thwarts and (optionally) an outboard motor. Bow towards -Z, waterline around y = 0.3.
static func boat_mesh(mats: Dictionary, hull: Color, band: Color, motor: bool) -> ArrayMesh:
	var mb := MeshBuilder.new()
	var m_hull := StandardMaterial3D.new()
	m_hull.albedo_color = hull
	m_hull.roughness = 0.5
	var m_band := StandardMaterial3D.new()
	m_band.albedo_color = band
	m_band.roughness = 0.5
	var m_in: Material = mats.boat_inside
	const L := 6.0
	const B := 1.9
	const D := 0.85
	const ST := 10
	var gun := []   # gunwale half-width, height per station (stern z=+L/2 .. bow z=-L/2)
	for i in ST + 1:
		var s := float(i) / ST              # 0 stern .. 1 bow
		var z := L * 0.5 - s * L
		var w := B * 0.5 * (1.0 - pow(maxf(0.0, (s - 0.35) / 0.65), 2.0)) * (0.82 + 0.18 * sin(minf(s * 3.0, 1.0) * PI * 0.5))
		var top := D + 0.25 * pow(s, 3.0)
		var keel := 0.12 * pow(s, 4.0)       # keel rises at the bow
		gun.append([z, maxf(w, 0.02), top, keel])
	for i in ST:
		var g0: Array = gun[i]
		var g1: Array = gun[i + 1]
		for side: float in [-1.0, 1.0]:
			var a := Vector3(side * g0[1], g0[2], g0[0])
			var b := Vector3(side * g1[1], g1[2], g1[0])
			var c0 := Vector3(side * g0[1] * 0.78, D * 0.32 + g0[3], g0[0])
			var c1 := Vector3(side * g1[1] * 0.78, D * 0.32 + g1[3], g1[0])
			var k0 := Vector3(0, g0[3], g0[0])
			var k1 := Vector3(0, g1[3], g1[0])
			var band0 := a.lerp(c0, 0.22)
			var band1 := b.lerp(c1, 0.22)
			var out := Vector3(side, 0.15, 0).normalized()
			mb.add_quad(m_band, a, b, band1, band0, out)
			mb.add_quad(m_hull, band0, band1, c1, c0, out)
			mb.add_quad(m_hull, c0, c1, k1, k0, Vector3(side * 0.5, -1.0, 0).normalized())
			# inside
			var off := Vector3(-side * 0.05, 0, 0)
			mb.add_quad(m_in, a + off, b + off, c1 + off + Vector3.UP * 0.02, c0 + off + Vector3.UP * 0.02, -out)
			# gunwale top
			mb.add_quad(m_band, a, b, b + off, a + off, Vector3.UP)
	# floor boards
	var fl := D * 0.36
	var first: Array = gun[0]
	var poly := PackedVector2Array()
	for i in ST + 1:
		poly.append(Vector2(gun[i][1] * 0.74, gun[i][0]))
	for i in range(ST, -1, -1):
		poly.append(Vector2(-gun[i][1] * 0.74, gun[i][0]))
	var tri := Geometry2D.triangulate_polygon(poly)
	for k in range(0, tri.size(), 3):
		var p0 := poly[tri[k]]
		var p1 := poly[tri[k + 1]]
		var p2 := poly[tri[k + 2]]
		mb.add_tri(m_in, Vector3(p0.x, fl, p0.y), Vector3(p1.x, fl, p1.y), Vector3(p2.x, fl, p2.y), Vector3.UP)
	# transom
	var zt: float = first[0]
	var wt: float = first[1]
	mb.add_quad(m_hull, Vector3(-wt, first[2], zt), Vector3(wt, first[2], zt), Vector3(wt * 0.78, D * 0.32, zt),
		Vector3(-wt * 0.78, D * 0.32, zt), Vector3.BACK)
	mb.add_quad(m_hull, Vector3(-wt * 0.78, D * 0.32, zt), Vector3(wt * 0.78, D * 0.32, zt), Vector3(0, 0, zt),
		Vector3(0, 0, zt), Vector3.BACK)
	# thwarts
	for z: float in [-1.3, 0.2, 1.9]:
		LandmarkBuilder._box(mb, m_in, Vector3(0, D - 0.28, z), Vector3(B * 0.9, 0.06, 0.3), Vector2.RIGHT, false)
	if motor:
		LandmarkBuilder._box(mb, mats.motor, Vector3(0, D - 0.1, zt + 0.25), Vector3(0.38, 0.5, 0.45), Vector2.RIGHT, false)
		LandmarkBuilder._box(mb, mats.motor, Vector3(0, D * 0.0 - 0.3, zt + 0.32), Vector3(0.1, D + 0.2, 0.14), Vector2.RIGHT, false)
	return mb.commit()
