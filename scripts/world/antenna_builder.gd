class_name AntennaBuilder
extends RefCounted
## The antenna farm on top of Morro Curral, around the radio mast (LandmarkBuilder._mast):
##  - lattice towers (three legs, cross bracing) carrying panel antennas and dishes
##  - monopoles with three-sector panels and microwave dishes
##  - a tall guyed mast with guy wires and a beacon
##  - ground satellite dishes and equipment shelters
##  - whip / yagi antennas on the roofs of the small buildings up there
##  - a cube radar building with a big dish turning on its roof (a ladder up the side)
##  - a radome (white golf ball), a weather mast with an anemometer and wind vane, and a
##    log-periodic antenna (the triangle of rods) on a short mast
## Spots are picked on free, not too steep ground near the summit. Everything is merged into
## one mesh (fades out far away: the main mast stays visible from town) with collision on
## the solid parts.

const SEARCH_RADIUS := 70.0
const DETAIL_RANGE := 900.0
const SEED := 7310

# kind, footprint radius (clearance)
const GROUND_KINDS := [
	["lattice", 3.2], ["monopole", 1.6], ["guyed", 9.0], ["dishes", 3.5], ["lattice_small", 2.4],
	["monopole", 1.6], ["shelter", 2.2], ["dishes", 3.5], ["radar_cube", 7.0], ["radome", 4.0],
	["met_mast", 1.5], ["log_periodic", 2.6],
]


static func build(map: MapData, mats: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "Antennas"
	var tower := {}
	for b in map.buildings:
		if b.kind == "tower":
			tower = b
	if tower.is_empty():
		return root
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var mb := MeshBuilder.new()
	var centre: Vector2 = tower.center
	var taken: Array = [[centre, tower.radius + 2.0]]
	var placed := 0
	for spec in GROUND_KINDS:
		var spot := _find_spot(map, centre, spec[1], taken, rng)
		if spot == Vector2.INF:
			continue
		taken.append([spot, spec[1]])
		var y := _ground_min(map, spot, spec[1] * 0.6)
		var face := (spot - centre).normalized() if spot != centre else Vector2.RIGHT
		match spec[0]:
			"lattice":
				_lattice(mb, mats, Vector3(spot.x, y, spot.y), 28.0, 2.6, rng)
			"lattice_small":
				_lattice(mb, mats, Vector3(spot.x, y, spot.y), 16.0, 1.6, rng)
			"monopole":
				_monopole(mb, mats, Vector3(spot.x, y, spot.y), rng.randf_range(16.0, 22.0), rng)
			"guyed":
				_guyed(mb, mats, map, Vector3(spot.x, y, spot.y), 42.0)
			"dishes":
				_ground_dishes(mb, mats, Vector3(spot.x, y, spot.y), face, rng)
			"shelter":
				_shelter(mb, mats, Vector3(spot.x, y, spot.y), face)
			"radar_cube":
				_radar_cube(mb, mats, root, Vector3(spot.x, y, spot.y), face)
			"radome":
				_radome(mb, mats, Vector3(spot.x, y, spot.y), face)
			"met_mast":
				_met_mast(mb, mats, Vector3(spot.x, y, spot.y))
			"log_periodic":
				_log_periodic(mb, mats, Vector3(spot.x, y, spot.y), face, rng)
		placed += 1
	# roof antennas on the small buildings around the summit
	var roofs := 0
	for i in map.buildings_near(centre, SEARCH_RADIUS):
		var b: Dictionary = map.buildings[i]
		if b.kind == "tower" or b.radius > 14.0:
			continue
		var p: Vector2 = b.center
		var y: float = b.top_ground + b.height
		match roofs % 3:
			0:
				_whips(mb, mats, Vector3(p.x, y, p.y), rng)
			1:
				_yagi_mast(mb, mats, Vector3(p.x, y, p.y), rng)
			2:
				_roof_dish(mb, mats, Vector3(p.x, y, p.y), (centre - p).normalized().rotated(rng.randf_range(-1, 1)))
		roofs += 1
	var mi := MeshInstance3D.new()
	mi.name = "AntennaFarm"
	mi.mesh = mb.commit()
	mi.visibility_range_end = DETAIL_RANGE
	root.add_child(mi)
	var body := mb.make_collision_body("AntennaCollision")
	if body:
		root.add_child(body)
	print("[bake] antennas: %d on the ground, %d on roofs" % [placed, roofs])
	return root


static func _find_spot(map: MapData, centre: Vector2, r: float, taken: Array, rng: RandomNumberGenerator) -> Vector2:
	var best := Vector2.INF
	var best_score := -INF
	for k in 160:
		var p := centre + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(10.0, SEARCH_RADIUS)
		if map.road_clearance(p, true) < r + 1.0 or map.inside_building(p, r + 1.0):
			continue
		var ok := true
		for t in taken:
			if p.distance_to(t[0]) < r + t[1] + 2.0:
				ok = false
				break
		if not ok:
			continue
		var n := map.normal_at(p.x, p.y)
		if n.y < 0.82:
			continue
		# prefer high, flat ground
		var score := map.height_at(p.x, p.y) + n.y * 8.0 - p.distance_to(centre) * 0.05
		if score > best_score:
			best_score = score
			best = p
	return best


static func _ground_min(map: MapData, p: Vector2, r: float) -> float:
	var y := map.height_at(p.x, p.y)
	for k in 8:
		var q := p + Vector2.from_angle(TAU * k / 8.0) * r
		y = minf(y, map.height_at(q.x, q.y))
	return y - 0.2


# ------------------------------------------------------------------ pieces --

## Square beam from a to b (side w).
static func beam(mb: MeshBuilder, mat: Material, a: Vector3, b: Vector3, w: float, collide := false) -> void:
	var d := b - a
	var len := d.length()
	if len < 1e-4:
		return
	d /= len
	var side := d.cross(Vector3.UP)
	if side.length() < 0.01:
		side = d.cross(Vector3.RIGHT)
	side = side.normalized() * w * 0.5
	var up := side.cross(d).normalized() * w * 0.5
	var c := [side + up, -side + up, -side - up, side - up]
	for i in 4:
		var p: Vector3 = c[i]
		var q: Vector3 = c[(i + 1) % 4]
		mb.add_quad(mat, a + p, b + p, b + q, a + q, ((p + q) * 0.5).normalized(),
			Vector2.ZERO, Vector2(len, 0), Vector2(len, w), Vector2(0, w), collide)


## Parabolic-ish dish: shallow cone of radius r at `centre`, facing `dir` (plus a feed arm).
static func dish(mb: MeshBuilder, mats: Dictionary, centre: Vector3, dir: Vector3, r: float) -> void:
	dir = dir.normalized()
	var side := dir.cross(Vector3.UP)
	if side.length() < 0.01:
		side = Vector3.RIGHT
	side = side.normalized()
	var up := side.cross(dir).normalized()
	const SEG := 12
	var apex := centre - dir * r * 0.3
	for i in SEG:
		var a0 := TAU * i / SEG
		var a1 := TAU * (i + 1) / SEG
		var p0 := centre + (side * cos(a0) + up * sin(a0)) * r
		var p1 := centre + (side * cos(a1) + up * sin(a1)) * r
		mb.add_tri(mats.dish, apex, p0, p1, dir)
		mb.add_tri(mats.dish, apex, p1, p0, -dir)
	beam(mb, mats.metal, centre, centre + dir * r * 0.9, 0.04)
	beam(mb, mats.metal, centre + up * r, centre + dir * r * 0.9, 0.025)
	LandmarkBuilder._box(mb, mats.motor, centre + dir * r * 0.9 - Vector3(0, 0.06, 0), Vector3(0.12, 0.12, 0.12), Vector2.RIGHT, false)


static func panel(mb: MeshBuilder, mats: Dictionary, base: Vector3, face: Vector2, h: float) -> void:
	LandmarkBuilder._box(mb, mats.white, base, Vector3(0.32, h, 0.12), Vector2(-face.y, face.x), false)


static func _lattice(mb: MeshBuilder, mats: Dictionary, base: Vector3, h: float, r0: float, rng: RandomNumberGenerator) -> void:
	var legs := []
	for k in 3:
		legs.append(Vector2.from_angle(TAU * k / 3.0 + rng.randf() * 0.5))
	var r1 := r0 * 0.25
	var levels := int(h / 2.5)
	var at := func(k: int, t: float) -> Vector3:
		var d: Vector2 = legs[k % 3]
		var r := lerpf(r0, r1, t)
		return base + Vector3(d.x * r, h * t, d.y * r)
	for k in 3:
		beam(mb, mats.metal, at.call(k, 0.0) - Vector3(0, 0.5, 0), at.call(k, 1.0), 0.14, true)
		for l in levels:
			var t0 := float(l) / levels
			var t1 := float(l + 1) / levels
			beam(mb, mats.metal, at.call(k, t1), at.call(k + 1, t1), 0.05)
			beam(mb, mats.metal, at.call(k, t0), at.call(k + 1, t1), 0.04)
	# platforms with panels and dishes near the top
	for t: float in [0.78, 0.95]:
		var c: Vector3 = base + Vector3(0, h * t, 0)
		var rr := lerpf(r0, r1, t) + 0.5
		LandmarkBuilder._prism(mb, mats.metal, c, rr, rr, 0.08, 3, legs[0].angle(), false)
		for k in 3:
			var d: Vector2 = legs[k].rotated(PI / 3.0)
			panel(mb, mats, c + Vector3(d.x, 0, d.y) * rr, d, 1.6)
	var dd: Vector2 = legs[1].rotated(PI / 3.0)
	dish(mb, mats, base + Vector3(0, h * 0.6, 0) + Vector3(dd.x, 0, dd.y) * (lerpf(r0, r1, 0.6) + 0.4), Vector3(dd.x, 0, dd.y), 0.9)
	beam(mb, mats.metal, base + Vector3(0, h, 0), base + Vector3(0, h + 4.0, 0), 0.06)
	LandmarkBuilder._box(mb, mats.beacon, base + Vector3(0, h + 4.0, 0), Vector3(0.25, 0.25, 0.25), Vector2.RIGHT, false)


static func _monopole(mb: MeshBuilder, mats: Dictionary, base: Vector3, h: float, rng: RandomNumberGenerator) -> void:
	LandmarkBuilder._prism(mb, mats.white, base - Vector3(0, 0.5, 0), 0.45, 0.22, h + 0.5, 8, 0.0, true)
	var top := base + Vector3(0, h, 0)
	var rot := rng.randf() * TAU
	# triangular head frame with three sectors of panels
	LandmarkBuilder._prism(mb, mats.metal, top - Vector3(0, 1.4, 0), 1.2, 1.2, 0.1, 3, rot, false)
	for k in 3:
		var d := Vector2.from_angle(rot + TAU * k / 3.0 + PI / 3.0)
		for s: float in [-0.4, 0.4]:
			var p: Vector2 = d * 0.75 + Vector2(-d.y, d.x) * s
			panel(mb, mats, top + Vector3(p.x, -2.2, p.y), d, 2.0)
	var dd := Vector2.from_angle(rot)
	dish(mb, mats, base + Vector3(dd.x * 0.6, h * 0.7, dd.y * 0.6), Vector3(dd.x, 0, dd.y), 0.6)
	dish(mb, mats, base + Vector3(-dd.y * 0.6, h * 0.6, dd.x * 0.6), Vector3(-dd.y, 0, dd.x), 0.45)


static func _guyed(mb: MeshBuilder, mats: Dictionary, map: MapData, base: Vector3, h: float) -> void:
	const SEG := 8
	for i in SEG:
		var a := base + Vector3(0, h * i / SEG, 0)
		var b := base + Vector3(0, h * (i + 1) / SEG, 0)
		# triangular lattice mast, alternating red / white
		var mat: Material = mats.mast_red if i % 2 == 0 else mats.white
		for k in 3:
			var d := Vector3.RIGHT.rotated(Vector3.UP, TAU * k / 3.0) * 0.35
			var d2 := Vector3.RIGHT.rotated(Vector3.UP, TAU * (k + 1) / 3.0) * 0.35
			beam(mb, mat, a + d - (Vector3(0, 0.5, 0) if i == 0 else Vector3.ZERO), b + d, 0.07, true)
			beam(mb, mat, a + d, b + d2, 0.03)
	# guy wires at three heights, anchored in three directions
	for k in 3:
		var dir := Vector2.from_angle(TAU * k / 3.0 + 0.4)
		var anchor2 := Vector2(base.x, base.z) + dir * h * 0.42
		var anchor := Vector3(anchor2.x, map.height_at(anchor2.x, anchor2.y), anchor2.y)
		LandmarkBuilder._box(mb, mats.stone, anchor - Vector3(0, 0.3, 0), Vector3(0.8, 0.6, 0.8), dir, true)
		for t: float in [0.35, 0.65, 0.95]:
			beam(mb, mats.metal, anchor + Vector3(0, 0.3, 0), base + Vector3(0, h * t, 0), 0.025)
	beam(mb, mats.metal, base + Vector3(0, h, 0), base + Vector3(0, h + 3.0, 0), 0.05)
	LandmarkBuilder._box(mb, mats.beacon, base + Vector3(0, h + 3.0, 0), Vector3(0.3, 0.3, 0.3), Vector2.RIGHT, false)


static func _ground_dishes(mb: MeshBuilder, mats: Dictionary, base: Vector3, face: Vector2, rng: RandomNumberGenerator) -> void:
	var side := Vector2(-face.y, face.x)
	LandmarkBuilder._box(mb, mats.stone, base - Vector3(0, 0.2, 0), Vector3(6.0, 0.45, 3.0), side, true)
	for s: float in [-1.6, 1.6]:
		var p: Vector2 = Vector2(base.x, base.z) + side * s
		var top := Vector3(p.x, base.y + 1.6, p.y)
		beam(mb, mats.metal, Vector3(p.x, base.y, p.y), top, 0.14, true)
		var elev := rng.randf_range(0.35, 0.9)
		var d := Vector3(face.x, 0, face.y).rotated(Vector3.UP, rng.randf_range(-0.6, 0.6))
		d = (d * cos(elev) + Vector3.UP * sin(elev)).normalized()
		dish(mb, mats, top + d * 0.3, d, rng.randf_range(1.1, 1.5))


static func _shelter(mb: MeshBuilder, mats: Dictionary, base: Vector3, face: Vector2) -> void:
	var right := Vector2(-face.y, face.x)
	LandmarkBuilder._box(mb, mats.shed_wall, base - Vector3(0, 0.3, 0), Vector3(3.2, 2.9, 2.6), right, true)
	LandmarkBuilder._box(mb, mats.shed_roof, base + Vector3(0, 2.6, 0), Vector3(3.5, 0.15, 2.9), right, true)
	var dp := Vector2(base.x, base.z) + face * 1.31
	LandmarkBuilder._box(mb, mats.shed_door, Vector3(dp.x, base.y, dp.y), Vector3(0.9, 2.0, 0.04), right, false)
	# cable bridge to nowhere in particular + AC unit
	var ac := Vector2(base.x, base.z) - face * 1.45
	LandmarkBuilder._box(mb, mats.white, Vector3(ac.x, base.y + 1.2, ac.y), Vector3(0.9, 0.6, 0.3), right, false)
	_whips(mb, mats, base + Vector3(0, 2.75, 0), null)


static func _whips(mb: MeshBuilder, mats: Dictionary, base: Vector3, rng: RandomNumberGenerator) -> void:
	for k in 4:
		var o := Vector2.from_angle(TAU * k / 4.0 + 0.3) * 0.6
		var h := 2.0 + 1.2 * float(k % 2)
		beam(mb, mats.metal, base + Vector3(o.x, 0, o.y), base + Vector3(o.x, h, o.y), 0.04)
		LandmarkBuilder._box(mb, mats.motor, base + Vector3(o.x, 0, o.y), Vector3(0.12, 0.25, 0.12), Vector2.RIGHT, false)


static func _yagi_mast(mb: MeshBuilder, mats: Dictionary, base: Vector3, rng: RandomNumberGenerator) -> void:
	var h := rng.randf_range(4.0, 6.5)
	beam(mb, mats.metal, base, base + Vector3(0, h, 0), 0.07)
	for level in 2:
		var y := h - 0.4 - level * 1.4
		var d := Vector3.RIGHT.rotated(Vector3.UP, rng.randf() * TAU)
		var c := base + Vector3(0, y, 0)
		beam(mb, mats.metal, c - d * 1.0, c + d * 1.0, 0.035)
		var side := d.cross(Vector3.UP).normalized()
		for e in 6:
			var p := c + d * lerpf(-0.9, 0.9, e / 5.0)
			var half := lerpf(0.55, 0.3, e / 5.0)
			beam(mb, mats.metal, p - side * half, p + side * half, 0.02)


static func _roof_dish(mb: MeshBuilder, mats: Dictionary, base: Vector3, face: Vector2) -> void:
	beam(mb, mats.metal, base, base + Vector3(0, 1.2, 0), 0.08)
	var d := (Vector3(face.x, 0, face.y) + Vector3.UP * 0.5).normalized()
	dish(mb, mats, base + Vector3(0, 1.2, 0) + d * 0.2, d, 0.7)


## A windowless cube building (radar station) with a big dish turning on a turntable on the
## roof, a railing round the roof edge and a yellow ladder up the back wall.
static func _radar_cube(mb: MeshBuilder, mats: Dictionary, root: Node3D, base: Vector3, face: Vector2) -> void:
	const S := 8.0
	const H := 7.0
	var right := Vector2(-face.y, face.x)
	var b2 := Vector2(base.x, base.z)
	LandmarkBuilder._box(mb, mats.stone, base - Vector3(0, 0.6, 0), Vector3(S + 0.8, 0.8, S + 0.8), right, true)
	LandmarkBuilder._box(mb, mats.white, base, Vector3(S, H, S), right, true)
	# panel seams and a darker band under the roof
	for k in 3:
		var t := (k + 1) * S / 4.0 - S * 0.5
		for sd: float in [-1.0, 1.0]:
			var p := b2 + right * t + face * (S * 0.5 + 0.02) * sd
			LandmarkBuilder._box(mb, mats.metal, Vector3(p.x, base.y, p.y), Vector3(0.06, H, 0.04), right, false)
			var q := b2 + face * t + right * (S * 0.5 + 0.02) * sd
			LandmarkBuilder._box(mb, mats.metal, Vector3(q.x, base.y, q.y), Vector3(0.04, H, 0.06), right, false)
	# (its top stays 2 cm under the roof: level with it, the two faces flicker)
	LandmarkBuilder._box(mb, mats.motor, base + Vector3(0, H - 0.52, 0), Vector3(S + 0.08, 0.5, S + 0.08), right, false)
	# door and AC units on the front
	var dp := b2 + face * (S * 0.5 + 0.03)
	LandmarkBuilder._box(mb, mats.shed_door, Vector3(dp.x, base.y, dp.y), Vector3(1.1, 2.2, 0.05), right, false)
	for sd: float in [-2.4, 2.4]:
		var ac := b2 + face * (S * 0.5 + 0.25) + right * sd
		LandmarkBuilder._box(mb, mats.white, Vector3(ac.x, base.y + 0.2, ac.y), Vector3(1.0, 0.8, 0.45), right, true)
	# roof railing
	var top := base.y + H
	var cs := [b2 + (right + face) * S * 0.5, b2 + (right - face) * S * 0.5, b2 + (-right - face) * S * 0.5, b2 + (-right + face) * S * 0.5]
	for i in 4:
		var a: Vector2 = cs[i]
		var c: Vector2 = cs[(i + 1) % 4]
		var inset := (b2 - a).normalized() * 0.15
		var inset2 := (b2 - c).normalized() * 0.15
		beam(mb, mats.metal, Vector3(a.x + inset.x, top + 1.05, a.y + inset.y), Vector3(c.x + inset2.x, top + 1.05, c.y + inset2.y), 0.05, true)
		beam(mb, mats.metal, Vector3(a.x + inset.x, top + 0.5, a.y + inset.y), Vector3(c.x + inset2.x, top + 0.5, c.y + inset2.y), 0.035)
		for k in 5:
			var p := (a + inset).lerp(c + inset2, k / 4.0)
			beam(mb, mats.metal, Vector3(p.x, top, p.y), Vector3(p.x, top + 1.05, p.y), 0.04)
	# turntable pedestal
	LandmarkBuilder._prism(mb, mats.metal, Vector3(base.x, top, base.z), 1.0, 0.8, 1.2, 12, 0.0, true)
	# the dish on its own node, turning
	var spin := Spinner.new()
	spin.name = "RadarDish"
	spin.position = Vector3(base.x, top + 1.2, base.z)
	spin.speed = 0.55
	var dmb := MeshBuilder.new()
	LandmarkBuilder._prism(dmb, mats.motor, Vector3.ZERO, 0.75, 0.75, 0.5, 12, 0.0, false)
	var d := (Vector3.FORWARD + Vector3.UP * 0.35).normalized()
	# the bowl high enough that its lower rim clears the drum, held at its apex by the boom
	const DISH_R := 3.2
	var dc := Vector3(0, 3.6, 0)
	var apex := dc - d * DISH_R * 0.3
	beam(dmb, mats.metal, Vector3(0, 0.5, 0), apex, 0.22)
	dish(dmb, mats, dc, d, DISH_R)
	# counterweight on an arm out behind the bowl (clear of it)
	var cw := apex - d * 1.1 + Vector3(0, -0.3, 0)
	beam(dmb, mats.metal, apex, cw, 0.12)
	LandmarkBuilder._box(dmb, mats.motor, cw - Vector3(0, 0.4, 0), Vector3(1.2, 0.8, 0.6), Vector2.RIGHT, false)
	var dmi := MeshInstance3D.new()
	dmi.name = "Dish"
	dmi.mesh = dmb.commit()
	dmi.visibility_range_end = DETAIL_RANGE
	spin.add_child(dmi)
	root.add_child(spin)
	# ladder up the back wall
	var back := b2 - face * (S * 0.5) + right * 2.0
	DevKit.ladder(mb, root, mats, Vector3(back.x, base.y, back.y), Vector3(-face.x, 0, -face.y), top)


## A radome: a white geodesic-looking ball on a short drum.
static func _radome(mb: MeshBuilder, mats: Dictionary, base: Vector3, face: Vector2) -> void:
	var right := Vector2(-face.y, face.x)
	LandmarkBuilder._prism(mb, mats.stone, base - Vector3(0, 0.4, 0), 3.4, 3.4, 0.6, 16, 0.0, true)
	LandmarkBuilder._prism(mb, mats.white, base + Vector3(0, 0.2, 0), 2.6, 2.6, 2.2, 16, 0.0, true)
	const R := 3.0
	var c := base + Vector3(0, 2.4 + R * 0.55, 0)
	const RINGS := 7
	const SEG := 16
	for i in RINGS:
		var t0 := lerpf(-0.55, 1.0, float(i) / RINGS) * PI * 0.5
		var t1 := lerpf(-0.55, 1.0, float(i + 1) / RINGS) * PI * 0.5
		for j in SEG:
			var a0 := TAU * j / SEG + i * 0.2
			var a1 := TAU * (j + 1) / SEG + i * 0.2
			var p := func(t: float, a: float) -> Vector3: return c + Vector3(cos(t) * cos(a), sin(t), cos(t) * sin(a)) * R
			var q0: Vector3 = p.call(t0, a0)
			var q1: Vector3 = p.call(t0, a1)
			var q2: Vector3 = p.call(t1, a1)
			var q3: Vector3 = p.call(t1, a0)
			mb.add_quad(mats.dish, q0, q1, q2, q3, ((q0 + q2) * 0.5 - c).normalized(), Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, true)
	var dp := Vector2(base.x, base.z) + face * 2.62
	LandmarkBuilder._box(mb, mats.shed_door, Vector3(dp.x, base.y + 0.2, dp.y), Vector3(0.9, 1.9, 0.05), right, false)


## A weather mast: thin lattice-ish pole, anemometer cups and a wind vane on top, a small
## instrument box and solar panel half way up.
static func _met_mast(mb: MeshBuilder, mats: Dictionary, base: Vector3) -> void:
	const H := 10.0
	beam(mb, mats.metal, base, base + Vector3(0, H, 0), 0.1, true)
	for k in 3:
		var o := Vector2.from_angle(TAU * k / 3.0) * 3.0
		beam(mb, mats.cable if mats.has("cable") else mats.metal, base + Vector3(o.x, 0, o.y), base + Vector3(0, H * 0.7, 0), 0.015)
	var top := base + Vector3(0, H, 0)
	beam(mb, mats.metal, top - Vector3(0.8, 0, 0), top + Vector3(0.8, 0, 0), 0.04)
	# anemometer: three cups on the right arm
	var an := top + Vector3(0.8, 0.25, 0)
	beam(mb, mats.metal, top + Vector3(0.8, 0, 0), an, 0.03)
	for k in 3:
		var o := Vector3(cos(TAU * k / 3.0), 0, sin(TAU * k / 3.0)) * 0.22
		beam(mb, mats.metal, an, an + o, 0.015)
		LandmarkBuilder._box(mb, mats.white, an + o * 1.3 - Vector3(0, 0.05, 0), Vector3(0.09, 0.09, 0.09), Vector2.RIGHT, false)
	# wind vane on the left arm
	var wv := top + Vector3(-0.8, 0.2, 0)
	beam(mb, mats.metal, top - Vector3(0.8, 0, 0), wv, 0.03)
	beam(mb, mats.metal, wv - Vector3(0, 0, 0.35), wv + Vector3(0, 0, 0.45), 0.025)
	mb.add_quad(mats.dev_red if mats.has("dev_red") else mats.white, wv + Vector3(0, -0.1, 0.25), wv + Vector3(0, -0.1, 0.5),
		wv + Vector3(0, 0.15, 0.5), wv + Vector3(0, 0.08, 0.25), Vector3.RIGHT)
	mb.add_quad(mats.dev_red if mats.has("dev_red") else mats.white, wv + Vector3(0, 0.08, 0.25), wv + Vector3(0, 0.15, 0.5),
		wv + Vector3(0, -0.1, 0.5), wv + Vector3(0, -0.1, 0.25), Vector3.LEFT)
	# instrument box and solar panel
	LandmarkBuilder._box(mb, mats.white, base + Vector3(0.2, 1.4, 0), Vector3(0.4, 0.5, 0.25), Vector2.RIGHT, false)
	var sp := base + Vector3(0, 3.2, 0.25)
	var tilt := Vector3(0, 0.35, 0.45)
	mb.add_quad(mats.motor, sp + Vector3(-0.4, 0, 0), sp + Vector3(0.4, 0, 0), sp + Vector3(0.4, 0, 0) + tilt, sp + Vector3(-0.4, 0, 0) + tilt,
		Vector3(0, 0.8, -0.6).normalized())
	mb.add_quad(mats.metal, sp + Vector3(-0.4, 0, 0) + tilt, sp + Vector3(0.4, 0, 0) + tilt, sp + Vector3(0.4, 0, 0), sp + Vector3(-0.4, 0, 0),
		Vector3(0, -0.8, 0.6).normalized())


## A log-periodic antenna: a boom with rods getting shorter towards the front, on a mast.
static func _log_periodic(mb: MeshBuilder, mats: Dictionary, base: Vector3, face: Vector2, rng: RandomNumberGenerator) -> void:
	const H := 9.0
	beam(mb, mats.metal, base, base + Vector3(0, H, 0), 0.16, true)
	LandmarkBuilder._box(mb, mats.stone, base - Vector3(0, 0.3, 0), Vector3(1.2, 0.5, 1.2), Vector2.RIGHT, true)
	var d := Vector3(face.x, 0, face.y).rotated(Vector3.UP, rng.randf_range(-1.0, 1.0)).normalized()
	var side := d.cross(Vector3.UP).normalized()
	var c := base + Vector3(0, H + 0.3, 0)
	beam(mb, mats.metal, c - d * 2.2, c + d * 1.6, 0.06)
	for e in 11:
		var t := e / 10.0
		var p := c + d * lerpf(-2.1, 1.5, t)
		var half := lerpf(2.4, 0.5, t)
		var up := Vector3.UP * (0.04 if e % 2 == 0 else -0.04)
		beam(mb, mats.metal, p + up, p + up + side * half * (1.0 if e % 2 == 0 else -1.0), 0.025)
		beam(mb, mats.metal, p - up, p - up - side * half * (1.0 if e % 2 == 0 else -1.0), 0.025)
