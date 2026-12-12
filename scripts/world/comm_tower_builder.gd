class_name CommTowerBuilder
extends RefCounted
## The telecommunications tower on the hill east of town (exports 93D6D7 / 75B70B): a tall
## four-legged lattice tower painted in red and white bands (aviation marking), cross-braced,
## with railed platforms carrying sector panels and microwave dishes aimed at the island's
## other relays, red aviation lights halfway up and on top, and a whip mast at the very top.
## At its foot a fenced compound with the equipment shelter, a generator, and the cable
## bridge carrying the feeders into the tower. Seen from all over town (no fade-out).

const EXPORTS := ["93D6D7", "75B70B"]   # the hill's summit is where these two overlap
const HEIGHT := 64.0           # lattice height (m); the top mast adds ~9 m
const BASE_HALF := 4.2         # half the side of the square base
const TOP_HALF := 0.9          # ...and of the top
const SECTION := 4.0           # bracing panel height
const CLEAR := 9.0             # m from buildings and roads
const SEED := 6421
const SQ2 := 1.4142136


static var _spot_cache := {}      # MapData -> Vector2 (INF: none)


## Where the tower stands (cached: the vegetation asks before the tower is built).
static func spot_for(map: MapData) -> Vector2:
	if not _spot_cache.has(map):
		var frame := _frame(map)
		_spot_cache[map] = Vector2.INF if frame.size == Vector2.ZERO else find_spot(map, frame)
	return _spot_cache[map]


## Inside the fenced compound (plus margin): nothing else grows or stands there.
static func in_compound(map: MapData, p: Vector2, margin := 0.0) -> bool:
	var c := spot_for(map)
	if c == Vector2.INF:
		return false
	var half := BASE_HALF + 5.5 + margin + 0.5
	var d := p - c
	return absf(d.x) < half * SQ2 and absf(d.y) < half * SQ2 and d.length() < half * SQ2


static func _frame(map: MapData) -> Rect2:
	var frame := Rect2()
	for code: String in EXPORTS:
		var f := map.export_frame(code)
		if f.size != Vector2.ZERO:
			frame = f if frame.size == Vector2.ZERO else frame.merge(f)
	return frame


static func build(map: MapData, mats: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "CommTower"
	if _frame(map).size == Vector2.ZERO:
		print("[bake] comm tower: none of the exports %s on this map" % [EXPORTS])
		return root
	var spot := spot_for(map)
	if spot == Vector2.INF:
		print("[bake] comm tower: no free hilltop in %s" % [EXPORTS])
		return root
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var mb := MeshBuilder.new()
	# the legs stand on the lowest ground under them (footings make up the rest)
	var y := INF
	for k in 4:
		var d: Vector2 = Vector2.from_angle(PI / 4.0 + TAU * k / 4.0) * BASE_HALF * SQ2
		y = minf(y, map.height_at(spot.x + d.x, spot.y + d.y))
	var base := Vector3(spot.x, y, spot.y)
	var face := (Vector2(0, 0) - spot).normalized()      # one face looks towards the town centre
	tower(mb, mats, map, base, face, rng)
	compound(mb, mats, map, base, face)
	var mi := MeshInstance3D.new()
	mi.name = "Tower"
	mi.mesh = mb.commit()
	root.add_child(mi)
	var body := mb.make_collision_body("TowerCollision")
	if body:
		root.add_child(body)
	print("[bake] comm tower: %.0f m at (%.0f, %.0f), ground %.1f m" % [HEIGHT + 9.0, spot.x, spot.y, y])
	return root


## Beside the buildings up on the hill (the station's shelters): the highest free ground within
## NEAR m of them, clear of them by the compound's size, of roads, and not too steep. Without
## buildings up there, the highest free ground in the squares.
const NEAR := 70.0
const ON_HILL := 30.0          # m above sea: a building this high up counts as on the hill


static func find_spot(map: MapData, frame: Rect2) -> Vector2:
	var station := Vector2.ZERO
	var n := 0
	for b in map.buildings:
		var c: Vector2 = b.center
		if frame.has_point(c) and float(b.top_ground) > map.sea_level + ON_HILL:
			station += c
			n += 1
	var area := frame
	if n > 0:
		station /= n
		area = Rect2(station - Vector2(NEAR, NEAR), Vector2(NEAR, NEAR) * 2.0)
	var best := Vector2.INF
	var best_h := -INF
	var x := area.position.x
	while x < area.end.x:
		var z := area.position.y
		while z < area.end.y:
			var p := Vector2(x, z)
			var h := map.height_at(x, z)
			if h > best_h and h > map.sea_level + 5.0 and (n == 0 or p.distance_to(station) < NEAR) \
					and not map.inside_building(p, BASE_HALF + 8.0) and map.road_clearance(p, true) > CLEAR:
				var lo := INF
				var hi := -INF
				for k in 8:
					var q := p + Vector2.from_angle(TAU * k / 8.0) * (BASE_HALF + 3.0)
					var hq := map.height_at(q.x, q.y)
					lo = minf(lo, hq)
					hi = maxf(hi, hq)
				if hi - lo < 4.0:
					best = p
					best_h = h
			z += 2.0
		x += 2.0
	return best


static func tower(mb: MeshBuilder, mats: Dictionary, map: MapData, base: Vector3, face: Vector2, rng: RandomNumberGenerator) -> void:
	var rot := face.angle() + PI / 4.0
	var corner := func(k: int, h: float) -> Vector3:
		var r: float = lerpf(BASE_HALF, TOP_HALF, h / HEIGHT) * SQ2
		var d: Vector2 = Vector2.from_angle(rot + TAU * (k % 4) / 4.0) * r
		return base + Vector3(d.x, h, d.y)
	# concrete footings, down to the ground under each leg
	for k in 4:
		var c: Vector3 = corner.call(k, 0.0)
		var g := map.height_at(c.x, c.z)
		LandmarkBuilder._box(mb, mats.stone, Vector3(c.x, minf(g, base.y) - 0.6, c.z), Vector3(1.4, base.y - minf(g, base.y) + 1.0, 1.4), face, true)
	var n := int(HEIGHT / SECTION)
	for i in n:
		var h0 := i * SECTION
		var h1 := h0 + SECTION
		# ICAO marking: seven-ish bands, red at both ends
		var mat: Material = mats.mast_red if (i / 2) % 2 == 0 else mats.white
		for k in 4:
			AntennaBuilder.beam(mb, mat, corner.call(k, h0), corner.call(k, h1), 0.16 - 0.08 * h0 / HEIGHT, true)
			AntennaBuilder.beam(mb, mat, corner.call(k, h1), corner.call(k + 1, h1), 0.07)
			# X bracing on every face
			AntennaBuilder.beam(mb, mat, corner.call(k, h0), corner.call(k + 1, h1), 0.05)
			AntennaBuilder.beam(mb, mat, corner.call(k + 1, h0), corner.call(k, h1), 0.05)
	# a climbing ladder up the inside of one leg, with the cable tray beside it
	var l0: Vector3 = corner.call(0, 0.0).lerp(base, 0.25)
	var l1: Vector3 = corner.call(0, HEIGHT).lerp(base + Vector3(0, HEIGHT, 0), 0.25)
	AntennaBuilder.beam(mb, mats.metal, l0, l1, 0.06)
	AntennaBuilder.beam(mb, mats.metal, l0 + Vector3(0.4, 0, 0), l1 + Vector3(0.4, 0, 0), 0.06)
	AntennaBuilder.beam(mb, mats.motor, l0 + Vector3(-0.35, 0, 0.2), l1 + Vector3(-0.35, 0, 0.2), 0.12)
	# platforms: grating, railing, antennas
	for spec: Array in [[HEIGHT * 0.47, 0, 3], [HEIGHT * 0.72, 2, 2], [HEIGHT * 0.9, 3, 0], [HEIGHT, 3, 1]]:
		var h: float = spec[0]
		var half := lerpf(BASE_HALF, TOP_HALF, h / HEIGHT) + 0.8
		var c := base + Vector3(0, h, 0)
		LandmarkBuilder._box(mb, mats.metal, c - Vector3(0, 0.08, 0), Vector3(half * 2, 0.08, half * 2), face, true)
		for k in 4:
			var a: Vector2 = Vector2.from_angle(rot + TAU * k / 4.0) * half * SQ2
			var b: Vector2 = Vector2.from_angle(rot + TAU * (k + 1) / 4.0) * half * SQ2
			AntennaBuilder.beam(mb, mats.metal, c + Vector3(a.x, 1.1, a.y), c + Vector3(b.x, 1.1, b.y), 0.04)
			AntennaBuilder.beam(mb, mats.metal, c + Vector3(a.x, 0, a.y), c + Vector3(a.x, 1.1, a.y), 0.04)
		# sector panels: on each face
		for k in 4:
			var d := Vector2.from_angle(face.angle() + TAU * k / 4.0)
			var side := Vector2(-d.y, d.x)
			for j in int(spec[1]):
				var o := d * (half + 0.15) + side * (float(j) - (float(spec[1]) - 1.0) * 0.5) * 0.9
				AntennaBuilder.panel(mb, mats, c + Vector3(o.x, 0.5, o.y), d, 2.4)
		# microwave dishes (relay links: the airport, Santa Maria, Palmeira, Pedra de Lume)
		for j in int(spec[2]):
			var d := Vector2.from_angle(rng.randf() * TAU)
			AntennaBuilder.dish(mb, mats, c + Vector3(d.x * (half + 0.4), -1.2 - j * 1.6, d.y * (half + 0.4)), Vector3(d.x, 0, d.y), rng.randf_range(0.6, 1.2))
	# aviation lights: the four corners halfway up, and the top
	for k in 4:
		var p: Vector3 = corner.call(k, HEIGHT * 0.5)
		LandmarkBuilder._box(mb, mats.beacon, p, Vector3(0.3, 0.3, 0.3), face, false)
	# top mast with a whip, and the top light
	var top := base + Vector3(0, HEIGHT, 0)
	LandmarkBuilder._prism(mb, mats.mast_red, top, 0.3, 0.18, 4.5, 6, 0.0, false)
	LandmarkBuilder._prism(mb, mats.white, top + Vector3(0, 4.5, 0), 0.18, 0.08, 3.5, 6, 0.0, false)
	AntennaBuilder.beam(mb, mats.metal, top + Vector3(0, 8.0, 0), top + Vector3(0, 9.5, 0), 0.03)
	LandmarkBuilder._box(mb, mats.beacon, top + Vector3(0, 8.0, 0), Vector3(0.4, 0.4, 0.4), face, false)


## Fence, shelter, generator and the cable bridge at the foot of the tower.
static func compound(mb: MeshBuilder, mats: Dictionary, map: MapData, base: Vector3, face: Vector2) -> void:
	var right := Vector2(-face.y, face.x)
	var c := Vector2(base.x, base.z)
	var half := BASE_HALF + 5.5
	var corners := []
	for k in 4:
		corners.append(c + (face * (1.0 if k in [0, 1] else -1.0) + right * (1.0 if k in [1, 2] else -1.0)) * half)
	for k in 4:
		var a: Vector2 = corners[k]
		var b: Vector2 = corners[(k + 1) % 4]
		var n := int(a.distance_to(b) / 2.5)
		for j in n:
			# a gate in the face looking at town
			if k == 0 and j in [n / 2 - 1, n / 2]:
				continue
			var p := a.lerp(b, float(j) / n)
			var q := a.lerp(b, float(j + 1) / n)
			var yp := map.height_at(p.x, p.y)
			var yq := map.height_at(q.x, q.y)
			AntennaBuilder.beam(mb, mats.metal, Vector3(p.x, yp - 0.3, p.y), Vector3(p.x, yp + 2.2, p.y), 0.05, true)
			for hh: float in [0.15, 1.1, 2.1]:
				AntennaBuilder.beam(mb, mats.metal, Vector3(p.x, yp + hh, p.y), Vector3(q.x, yq + hh, q.y), 0.02)
			# chain-link: a thin see-through mesh is too costly; diagonal wires suggest it
			AntennaBuilder.beam(mb, mats.metal, Vector3(p.x, yp + 0.15, p.y), Vector3(q.x, yq + 2.1, q.y), 0.01, true)
	# the shelter beside the tower, door to the gate
	var sp := c + face * (BASE_HALF + 2.6) + right * (BASE_HALF - 0.8)
	AntennaBuilder._shelter(mb, mats, Vector3(sp.x, map.height_at(sp.x, sp.y), sp.y), face)
	# generator on a plinth
	var gp := c + face * (BASE_HALF + 2.6) - right * (BASE_HALF - 0.5)
	var gy := map.height_at(gp.x, gp.y)
	LandmarkBuilder._box(mb, mats.stone, Vector3(gp.x, gy - 0.3, gp.y), Vector3(2.4, 0.45, 1.4), right, true)
	LandmarkBuilder._box(mb, mats.white, Vector3(gp.x, gy + 0.15, gp.y), Vector3(2.0, 1.3, 1.0), right, true)
	AntennaBuilder.beam(mb, mats.metal, Vector3(gp.x, gy + 1.45, gp.y) + Vector3(right.x, 0, right.y) * 0.6, Vector3(gp.x, gy + 2.2, gp.y) + Vector3(right.x, 0, right.y) * 0.6, 0.06)
	# cable bridge from the shelter into the tower at 3 m
	var sh := Vector3(sp.x, map.height_at(sp.x, sp.y) + 2.4, sp.y)
	var tw := base + Vector3(0, 3.0, 0)
	AntennaBuilder.beam(mb, mats.metal, sh, tw, 0.18)
	for t: float in [0.0, 0.33, 0.66]:
		var p := sh.lerp(tw, t)
		var g := map.height_at(p.x, p.z)
		AntennaBuilder.beam(mb, mats.metal, Vector3(p.x, g - 0.2, p.z), p, 0.06, true)
