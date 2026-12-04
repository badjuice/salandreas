class_name BridgeBuilder
extends RefCounted
## Bridges to the development islands (tools/islands.py):
##  - "suspension": the Ponte Suspensa from the ring road to the zoo islet. Arched deck,
##    two portal towers on piers, main cables (parabolic between the towers, straight back
##    stays to the anchorages), vertical hangers, railings and lamps.
##  - "foot": footbridges between the islets, one span hung from A-frame towers at each end.
## The deck and railings have collision; cables and hangers are visual only.

const STEP := 3.0          # deck segment length (m)


static func build(map: MapData, mats: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "Bridges"
	for b in map.bridges:
		var mb := MeshBuilder.new()
		mb.planar_uv = {mats.road: true}
		if b.kind == "suspension":
			_suspension(mb, map, b, mats)
		else:
			_foot(mb, map, b, mats)
		var mi := MeshInstance3D.new()
		mi.name = b.name.replace(" ", "_")
		mi.mesh = mb.commit()
		root.add_child(mi)
		var body := mb.make_collision_body(mi.name + "_Collision")
		if body:
			root.add_child(body)
	return root


## Deck height along the bridge: straight between the ends plus an arch.
static func deck_y(b: Dictionary, t: float, arch: float) -> float:
	return lerpf(b.a.y, b.b.y, t) + arch * sin(PI * t)


static func _frame(b: Dictionary) -> Array:
	var a2 := Vector2(b.a.x, b.a.z)
	var b2 := Vector2(b.b.x, b.b.z)
	var d := (b2 - a2).normalized()
	return [a2, b2, d, Vector2(-d.y, d.x), a2.distance_to(b2)]


static func _deck(mb: MeshBuilder, b: Dictionary, arch: float, top_mat: Material, side_mat: Material,
		rail_mat: Material, thick: float) -> void:
	var f := _frame(b)
	var a2: Vector2 = f[0]
	var d: Vector2 = f[2]
	var side: Vector2 = f[3]
	var L: float = f[4]
	var hw: float = b.width * 0.5
	var n := maxi(2, ceili(L / STEP))
	for i in n:
		var t0 := float(i) / n
		var t1 := float(i + 1) / n
		var p0 := a2 + d * L * t0
		var p1 := a2 + d * L * t1
		var y0 := deck_y(b, t0, arch)
		var y1 := deck_y(b, t1, arch)
		var l0 := Vector3(p0.x - side.x * hw, y0, p0.y - side.y * hw)
		var r0 := Vector3(p0.x + side.x * hw, y0, p0.y + side.y * hw)
		var l1 := Vector3(p1.x - side.x * hw, y1, p1.y - side.y * hw)
		var r1 := Vector3(p1.x + side.x * hw, y1, p1.y + side.y * hw)
		var up := Vector3(0, thick, 0)
		mb.add_quad(top_mat, l0, l1, r1, r0, Vector3.UP, Vector2(0, 0), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), true)
		mb.add_quad(side_mat, l0 - up, l1 - up, r1 - up, r0 - up, Vector3.DOWN)
		var s3 := Vector3(side.x, 0, side.y)
		mb.add_quad(side_mat, l0, l1, l1 - up, l0 - up, -s3)
		mb.add_quad(side_mat, r0, r1, r1 - up, r0 - up, s3)
		# railings: posts + top rail, solid (collision) panel so nobody falls off
		for s: float in [-1.0, 1.0]:
			var e0 := Vector3(p0.x + side.x * hw * s, y0, p0.y + side.y * hw * s)
			var e1 := Vector3(p1.x + side.x * hw * s, y1, p1.y + side.y * hw * s)
			var rh := Vector3(0, 1.15, 0)
			AntennaBuilder.beam(mb, rail_mat, e0 + rh, e1 + rh, 0.07)
			AntennaBuilder.beam(mb, rail_mat, e0 + rh * 0.5, e1 + rh * 0.5, 0.04)
			AntennaBuilder.beam(mb, rail_mat, e0, e0 + rh, 0.06)
			mb.add_collision_quad(e0, e1, e1 + rh, e0 + rh)


static func _suspension(mb: MeshBuilder, map: MapData, b: Dictionary, mats: Dictionary) -> void:
	const ARCH := 5.5
	const TOWER_T := [0.2, 0.8]
	const TOWER_H := 30.0
	const CABLE_LOW := 2.2       # cable height above the deck at mid-span
	var f := _frame(b)
	var a2: Vector2 = f[0]
	var d: Vector2 = f[2]
	var side: Vector2 = f[3]
	var L: float = f[4]
	var hw: float = b.width * 0.5
	_deck(mb, b, ARCH, mats.road, mats.bridge_steel, mats.metal, 0.8)
	var tower_top := []
	for tt: float in TOWER_T:
		var c := a2 + d * L * tt
		var yd := deck_y(b, tt, ARCH)
		var ground := map.height_at(c.x, c.y)
		for s: float in [-1.0, 1.0]:
			var p := c + side * (hw + 0.9) * s
			var base := Vector3(p.x, minf(ground, map.sea_level) - 2.0, p.y)
			# pier below the deck, pylon above
			LandmarkBuilder._box(mb, mats.stone, base, Vector3(2.4, yd - base.y - 0.8, 2.4), d, true)
			AntennaBuilder.beam(mb, mats.bridge_steel, Vector3(p.x, yd - 0.8, p.y), Vector3(p.x, yd + TOWER_H, p.y), 1.3, true)
		# cross beams of the portal
		for h: float in [TOWER_H * 0.55, TOWER_H - 1.0]:
			var l := c - side * (hw + 0.9)
			var r := c + side * (hw + 0.9)
			AntennaBuilder.beam(mb, mats.bridge_steel, Vector3(l.x, yd + h, l.y), Vector3(r.x, yd + h, r.y), 1.0)
		LandmarkBuilder._box(mb, mats.beacon, Vector3(c.x, yd + TOWER_H + 0.2, c.y), Vector3(0.5, 0.5, 0.5), d, false)
		tower_top.append(yd + TOWER_H - 0.3)
	# main cables: back stays from the deck ends to the towers, parabola between the towers
	for s: float in [-1.0, 1.0]:
		var off := side * (hw + 0.9) * s
		var prev := Vector3.INF
		var n := 90
		for i in n + 1:
			var t := float(i) / n
			var p := a2 + d * L * t + off
			var y: float
			if t < TOWER_T[0]:
				y = lerpf(deck_y(b, 0.0, ARCH) + 1.2, tower_top[0], t / TOWER_T[0])
			elif t > TOWER_T[1]:
				y = lerpf(tower_top[1], deck_y(b, 1.0, ARCH) + 1.2, (t - TOWER_T[1]) / (1.0 - TOWER_T[1]))
			else:
				var u := (t - TOWER_T[0]) / (TOWER_T[1] - TOWER_T[0])
				var top := lerpf(tower_top[0], tower_top[1], u)
				var low := deck_y(b, t, ARCH) + CABLE_LOW
				y = low + (top - low) * pow(2.0 * u - 1.0, 2.0)
			var q := Vector3(p.x, y, p.y)
			if prev != Vector3.INF:
				AntennaBuilder.beam(mb, mats.cable, prev, q, 0.22)
			# hangers every few metres
			if i > 0 and i < n and i % 2 == 0:
				var yd := deck_y(b, t, ARCH)
				if y - yd > 1.3:
					AntennaBuilder.beam(mb, mats.cable, Vector3(p.x, yd + 1.15, p.y), q, 0.05)
			prev = q
	# lamps along the deck
	var k := 0
	for i in range(8, int(L) - 8, 24):
		var t := float(i) / L
		var s := -1.0 if k % 2 == 0 else 1.0
		var p := a2 + d * float(i) + side * (hw - 0.15) * s
		var yd := deck_y(b, t, ARCH)
		AntennaBuilder.beam(mb, mats.metal, Vector3(p.x, yd, p.y), Vector3(p.x, yd + 5.5, p.y), 0.12)
		var arm := p - side * s * 0.9
		AntennaBuilder.beam(mb, mats.metal, Vector3(p.x, yd + 5.5, p.y), Vector3(arm.x, yd + 5.6, arm.y), 0.08)
		LandmarkBuilder._box(mb, mats.lamp, Vector3(arm.x, yd + 5.35, arm.y), Vector3(0.5, 0.2, 0.25), d, false)
		k += 1
	# abutments where the deck meets the ground
	for e in [[a2, 0.0], [a2 + d * L, 1.0]]:
		var p: Vector2 = e[0]
		var y := deck_y(b, e[1], ARCH)
		var g := map.height_at(p.x, p.y)
		LandmarkBuilder._box(mb, mats.stone, Vector3(p.x, minf(g, y) - 3.0, p.y), Vector3(b.width + 1.0, y - minf(g, y) + 2.2, 3.0), side, true)


static func _foot(mb: MeshBuilder, map: MapData, b: Dictionary, mats: Dictionary) -> void:
	const ARCH := 1.4
	const TOWER_H := 6.0
	var f := _frame(b)
	var a2: Vector2 = f[0]
	var d: Vector2 = f[2]
	var side: Vector2 = f[3]
	var L: float = f[4]
	var hw: float = b.width * 0.5
	_deck(mb, b, ARCH, mats.deck, mats.pile, mats.pile, 0.35)
	var tops := []
	for e in [[a2 + d * 1.0, 0.0], [a2 + d * (L - 1.0), 1.0]]:
		var c: Vector2 = e[0]
		var yd := deck_y(b, e[1], ARCH)
		for s: float in [-1.0, 1.0]:
			var p := c + side * (hw + 0.35) * s
			AntennaBuilder.beam(mb, mats.pile, Vector3(p.x, yd - 1.0, p.y), Vector3(c.x, yd + TOWER_H, c.y) + Vector3(side.x, 0, side.y) * s * 0.6, 0.35, true)
		tops.append(yd + TOWER_H - 0.2)
	for s: float in [-1.0, 1.0]:
		var off := side * (hw + 0.1) * s
		var prev := Vector3.INF
		var n := 30
		for i in n + 1:
			var t := float(i) / n
			var p := a2 + d * L * t + off
			var top := lerpf(tops[0], tops[1], t)
			var low := deck_y(b, t, ARCH) + 1.3
			var y := low + (top - low) * pow(2.0 * t - 1.0, 2.0)
			var q := Vector3(p.x, y, p.y)
			if prev != Vector3.INF:
				AntennaBuilder.beam(mb, mats.cable, prev, q, 0.08)
			if i > 0 and i < n:
				AntennaBuilder.beam(mb, mats.cable, Vector3(p.x, deck_y(b, t, ARCH) + 1.15, p.y), q, 0.025)
			prev = q
