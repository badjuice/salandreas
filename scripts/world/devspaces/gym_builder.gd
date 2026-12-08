class_name GymBuilder
extends RefCounted
## The gym islet: test cases for every movement mechanic, measured and colour coded from the
## player's own numbers (read from the Player script, so the gym updates itself when the
## movement is tuned):
##   green = easy, orange = hard but possible, red = impossible
##  - jump gaps between platforms (sprint / jog jump distance computed from jump physics)
##  - ledge heights on thick blocks (walk / climb on / jump + grab / out of reach)
##  - thin walls (spinning vault / too high) and an alley wall replica
##  - slopes from 10° to 60° (walkable up to the floor angle)
##  - crouch tunnels of different heights
##  - a stepped tower with 3, 6 and 9 m ladders, and a long wall to shimmy along
##  - depth posts going out into the sea (wade / swim / dive)
## Every case also leaves a Marker3D in the "gym_case" group, so tests/test_gym.gd can run the
## player through the whole gym automatically.

const C_GREEN := "dev_green"
const C_ORANGE := "dev_orange"
const C_RED := "dev_red"


static func build(map: MapData, mats: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "Gym"
	var isl := map.island("gym")
	if isl.is_empty():
		return root
	var mb := MeshBuilder.new()
	var y: float = isl.plateau
	var c: Vector2 = isl.center
	var half := map.island_flat_half(isl)
	var cases := Node3D.new()
	cases.name = "Cases"
	root.add_child(cases)
	var labels := Node3D.new()
	labels.name = "Labels"
	root.add_child(labels)
	DevKit.floor_slab(mb, mats, c, half, y + 0.02)

	# player numbers
	var P: Player = (load("res://scripts/player/player.gd") as GDScript).new()
	var g: float = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)
	var v0 := sqrt(2.0 * g * P.rise_gravity_scale * P.jump_height)
	var air := v0 / (g * P.rise_gravity_scale) + sqrt(2.0 * P.jump_height / (g * P.fall_gravity_scale))
	var sprint_jump := P.sprint_speed * air
	var jog_jump := P.jog_speed * air
	var reach := P.jump_height + P.grab_max
	var nums := {"jump_h": P.jump_height, "sprint_jump": sprint_jump, "jog_jump": jog_jump, "reach": reach,
		"vault_min": P.vault_min, "vault_max": P.vault_max, "climb_max": P.climb_max, "step_max": P.step_max, "vault_thick": P.vault_max_thickness,
		"crouch_h": P.crouch_height, "stand_h": P.stand_height, "slope": 50.0, "swim_depth": P.swim_depth,
		"grab_min": P.grab_min, "grab_max": P.grab_max, "radius": P.radius}
	P.free()
	var at := func(u: float, v: float) -> Vector3:
		return Vector3(c.x + u, y, c.y + v)
	var u0 := -half.x + 2.0

	# --- jump gaps ------------------------------------------------------------------
	var vrow := -half.y + 4.0
	var u := u0
	var gaps := [1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0]
	# always end with one gap nobody makes (red), whatever the tuning
	var too_far := ceilf(sprint_jump + nums.radius + 0.5)
	if too_far > gaps[-1]:
		gaps.append(too_far)
	for i in gaps.size() + 1:
		var base: Vector3 = at.call(u + 1.0, vrow)
		LandmarkBuilder._box(mb, mats.dev_grey, base, Vector3(2.0, 1.0, 3.0), Vector2.RIGHT, true)
		if i < gaps.size():
			var gap: float = gaps[i]
			# the capsule's rounded bottom catches the far edge: add the body radius
			var col := C_GREEN if gap <= jog_jump + nums.radius else (C_ORANGE if gap <= sprint_jump + nums.radius else C_RED)
			var mid: Vector3 = at.call(u + 2.0 + gap * 0.5, vrow)
			LandmarkBuilder._box(mb, mats[col], mid + Vector3(0, 0.01, 0), Vector3(gap, 0.02, 3.0), Vector2.RIGHT, false)
			DevKit.label(labels, mid + Vector3(0, 1.6, 1.6), "%.0f m" % gap, 72, 0.008, 0.0, false, _tint(col))
			_case(cases, "jump_gap_%.0f" % gap, at.call(u + 1.0 - 0.6, vrow) + Vector3(0, 1.0, 0), Vector2.RIGHT, "jump_gap",
				{"gap": gap, "land_u": c.x + u + 2.0 + gap + 1.0, "expect": col != C_RED})
			u += 2.0 + gap
	DevKit.plaque(mb, labels, mats, at.call(u0 - 1.0 + 0.0, vrow + 3.6), Vector2(0, 1), "JUMP GAPS", "Green jog · orange sprint · red no", 4.0, 1.1)

	# --- ledge heights on thick blocks ----------------------------------------------
	vrow = -half.y + 13.0
	u = u0
	var h := 0.25
	while h <= 4.01:
		var col := C_GREEN
		var what := ""
		if h < nums.vault_min:
			what = "step" if h <= 0.3 else "jump"
		elif h <= nums.climb_max:
			what = "climb"
		elif h <= reach:
			col = C_ORANGE
			what = "grab"
		else:
			col = C_RED
			what = "-"
		var base: Vector3 = at.call(u + 0.75, vrow)
		LandmarkBuilder._box(mb, mats[col], base, Vector3(1.5, h, 2.5), Vector2.RIGHT, true)
		DevKit.label(labels, base + Vector3(0, h + 0.5, 1.4), "%.2f\n%s" % [h, what], 44, 0.006, 0.0, false)
		if absf(h - 1.0) < 0.01 or absf(h - 2.5) < 0.01 or absf(h - 3.25) < 0.01 or absf(h - 4.0) < 0.01:
			_case(cases, "ledge_%.2f" % h, base + Vector3(0, 0, 2.6), Vector2(0, -1), "ledge",
				{"height": h, "top": base.y + h, "expect": col != C_RED})
		u += 2.0
		h += 0.25
	DevKit.plaque(mb, labels, mats, at.call(u + 1.5, vrow + 0.5), Vector2(0, 1), "LEDGES", "Climb, or jump and grab. A/D shimmy", 3.6, 1.1)

	# --- thin walls: spinning vault ---------------------------------------------------
	vrow = -half.y + 21.0
	u = u0
	for wh: float in [0.5, 0.75, 1.0, 1.25, 1.5, 2.6, 3.7]:
		var col := C_GREEN if wh <= nums.climb_max else (C_ORANGE if wh <= reach else C_RED)
		var base: Vector3 = at.call(u + 1.5, vrow)
		LandmarkBuilder._box(mb, mats[col], base, Vector3(3.0, wh, 0.3), Vector2.RIGHT, true)
		var txt := "%.2f m\n%s" % [wh, "vault" if wh <= nums.vault_max else ("climb over" if wh <= nums.climb_max else ("grab" if wh <= reach else "alley wall"))]
		DevKit.label(labels, base + Vector3(0, wh + 0.5, 0.3), txt, 44, 0.006, 0.0, false)
		if wh <= 1.5:
			_case(cases, "vault_%.2f" % wh, base + Vector3(0, 0, 2.5), Vector2(0, -1), "vault",
				{"height": wh, "beyond_v": base.z - 1.0, "expect": wh <= nums.climb_max})
		u += 4.0
	DevKit.plaque(mb, labels, mats, at.call(u + 1.0, vrow), Vector2(0, 1), "VAULT", "Run at it, press Space", 3.0, 1.1)

	# --- slopes ---------------------------------------------------------------------------
	vrow = 10.0
	u = u0
	for ang: float in [10.0, 20.0, 30.0, 40.0, 45.0, 50.0, 55.0, 60.0]:
		var col := C_GREEN if ang < nums.slope - 2.0 else (C_ORANGE if ang <= nums.slope else C_RED)
		var rise := 2.0
		var run := rise / tan(deg_to_rad(ang))
		_ramp(mb, mats[col], at.call(u + 1.25, vrow + 2.0), at.call(u + 1.25, vrow + 2.0 - run), rise)
		DevKit.label(labels, at.call(u + 1.25, vrow + 2.6) + Vector3(0, 0.6, 0), "%.0f°" % ang, 64, 0.008, 0.0, false, _tint(col))
		if ang == 40.0 or ang == 55.0:
			_case(cases, "slope_%.0f" % ang, at.call(u + 1.25, vrow + 4.5), Vector2(0, -1), "slope",
				{"top": y + rise, "expect": ang <= nums.slope})
		u += 3.5
	DevKit.plaque(mb, labels, mats, at.call(u + 1.5, vrow + 2.0), Vector2(0, 1), "SLOPES", "Up to %.0f°" % nums.slope, 2.6, 1.0)

	# --- crouch tunnels ----------------------------------------------------------------
	vrow = half.y - 6.0
	u = u0
	for th: float in [0.9, 1.25, 1.5, 2.0]:
		var col := C_GREEN if th >= nums.stand_h + 0.1 else (C_ORANGE if th >= nums.crouch_h + 0.05 else C_RED)
		_tunnel(mb, mats, mats[col], at.call(u + 1.25, vrow), th)
		DevKit.label(labels, at.call(u + 1.25, vrow + 2.5) + Vector3(0, th + 0.7, 0), "%.2f m\n%s" % [th,
			"walk" if th >= nums.stand_h + 0.1 else ("crouch / roll" if th >= nums.crouch_h + 0.05 else "-")], 44, 0.006)
		if th < 2.0:
			_case(cases, "tunnel_%.2f" % th, at.call(u + 1.25, vrow + 4.0), Vector2(0, -1), "tunnel",
				{"height": th, "beyond_v": c.y + vrow - 3.0, "expect": th >= nums.crouch_h + 0.05})
		u += 4.0
	DevKit.plaque(mb, labels, mats, at.call(u + 1.0, vrow + 1.0), Vector2(0, 1), "CROUCH", "C crouch · Q roll", 2.8, 1.0)

	# --- stairs: walked up one step at a time up to the step height, taller risers need a jump
	u += 5.0
	for rise: float in [0.18, 0.27, 0.36, 0.45]:
		var col := C_GREEN if rise <= nums.step_max else C_RED
		var n := 6
		var first: Vector3 = at.call(u + 1.25, vrow + 1.5)
		for i in n:
			LandmarkBuilder._box(mb, mats[col] if i % 2 == 0 else mats.dev_grey, first + Vector3(0, 0, -i * 0.3 - 0.15),
				Vector3(2.5, (i + 1) * rise, 0.3), Vector2.RIGHT, true)
		LandmarkBuilder._box(mb, mats.dev_grey, first + Vector3(0, 0, -n * 0.3 - 0.75), Vector3(2.5, n * rise, 1.5), Vector2.RIGHT, true)
		DevKit.label(labels, first + Vector3(0, n * rise + 1.0, 0.4), "%.0f cm\n%s" % [rise * 100.0, "steps" if rise <= nums.step_max else "jump"], 44, 0.006)
		_case(cases, "stairs_%.0f" % (rise * 100.0), first + Vector3(0, 0, 2.5), Vector2(0, -1), "slope",
			{"top": y + n * rise, "expect": rise <= nums.step_max})
		u += 4.0
	DevKit.plaque(mb, labels, mats, at.call(u + 1.0, vrow + 1.0), Vector2(0, 1), "STAIRS", "Up to %.0f cm a step" % (nums.step_max * 100.0), 2.8, 1.0)

	# --- ladder tower + shimmy wall (east half) -----------------------------------------
	var tw: Vector3 = at.call(half.x - 12.0, -half.y + 8.0)
	var k := 0
	for th: float in [3.0, 6.0, 9.0]:
		var base := tw + Vector3(k * 4.0, 0, 0)
		LandmarkBuilder._box(mb, mats.dev_grey, base, Vector3(4.0, th, 4.0), Vector2.RIGHT, true)
		var foot := base + Vector3(0, 0, 2.0)
		DevKit.ladder(mb, root, mats, foot, Vector3(0, 0, 1), y + th)
		DevKit.label(labels, foot + Vector3(1.4, 2.2, 0.3), "ladder %.0f m" % th, 44, 0.006)
		_case(cases, "ladder_%.0f" % th, foot + Vector3(0, 0, 1.2), Vector2(0, -1), "ladder", {"top": y + th, "expect": true})
		k += 1
	var sw: Vector3 = at.call(half.x - 16.0, 2.0)
	LandmarkBuilder._box(mb, mats.dev_orange, sw, Vector3(9.0, 2.6, 0.4), Vector2.RIGHT, true)
	LandmarkBuilder._box(mb, mats.dev_orange, sw + Vector3(10.5, 0, 0), Vector3(9.0, 2.6, 0.4), Vector2.RIGHT, true)
	DevKit.label(labels, sw + Vector3(5.25, 3.2, 0.3), "shimmy wall 2.60 m", 44, 0.006)
	_case(cases, "hang_2.60", sw + Vector3(-2.0, 0, 1.0), Vector2(0, -1), "hang", {"top": y + 2.6, "expect": true})

	# --- vehicle ramps (0.15): kickers to jump a quad or a car off, facing east with a long
	# run-up from the west edge (the free band between the vault row and the slopes) -------
	var rp := ramp_spot(map)
	for kk in 2:
		var rise := 1.0 + kk
		var run := rise * 4.0
		var base := rp + Vector3(0, 0, -2.6 + kk * 5.2)
		for sd: float in [-1.25, 1.25]:
			_ramp(mb, mats[C_ORANGE if kk == 0 else C_RED], base + Vector3(0, 0, sd), base + Vector3(run, 0, sd), rise)
		DevKit.label(labels, base + Vector3(run, rise + 1.0, 0), "kicker %.0f m" % rise, 44, 0.006)
	DevKit.plaque(mb, labels, mats, rp + Vector3(-6.0, 0, -6.5), Vector2(0, 1), "VEHICLE RAMPS",
		"Take the quad or the pickup off them", 3.0, 1.0)

	# --- depth posts out into the sea (south shore) ---------------------------------------
	var dir := Vector2(0, 1)
	var start := c + Vector2(0, isl.radii.y * 0.78)
	for i in 14:
		var p := start + dir * (i * 4.0)
		var gnd := map.height_at(p.x, p.y)
		var depth := map.sea_level - gnd
		if depth < 0.1:
			continue
		var col := C_GREEN if depth < nums.swim_depth else (C_ORANGE if depth < 2.0 else "dev_blue")
		AntennaBuilder.beam(mb, mats[col], Vector3(p.x, gnd - 0.2, p.y), Vector3(p.x, map.sea_level + 1.4, p.y), 0.18)
		DevKit.label(labels, Vector3(p.x, map.sea_level + 1.8, p.y), "%.1f m\n%s" % [depth,
			"wade" if depth < nums.swim_depth else ("swim" if depth < 2.0 else "dive")], 40, 0.006, 0.0, true)
	DevKit.plaque(mb, labels, mats, Vector3(start.x + 3.0, y, start.y - 6.0), Vector2(0, -1), "WATER", "C dive · Space up", 2.8, 1.0)

	# --- way in: title, scale reference, pads ---------------------------------------------
	var entry: Vector3 = at.call(half.x - 4.0, half.y - 8.0)
	DevKit.label(labels, entry + Vector3(-3.0, 4.2, 0), "GINÁSIO  ·  GYM", 128, 0.012, -PI / 2.0 + 0.6, false, Color(1.0, 0.85, 0.35))
	DevKit.scale_ref(mb, labels, mats, entry + Vector3(-3.0, 0, -5.0))
	_pads(mb, root, mats, map, entry, "gym")

	var mi := MeshInstance3D.new()
	mi.name = "GymMesh"
	DevKit.check_signs(mb, root, "gym")
	mi.mesh = mb.commit()
	mi.visibility_range_end = 600.0
	root.add_child(mi)
	root.add_child(mb.make_collision_body("GymCollision"))
	print("[bake] gym: %d test cases (sprint jump %.1f m, jog jump %.1f m, reach %.2f m)" % [
		cases.get_child_count(), sprint_jump, jog_jump, reach])
	return root


static func _tint(col: String) -> Color:
	return {C_GREEN: Color(0.5, 1.0, 0.5), C_ORANGE: Color(1.0, 0.75, 0.3), C_RED: Color(1.0, 0.45, 0.4)}.get(col, Color.WHITE)


## Test case marker: start position, the direction to go, what kind of test and what to expect.
static func _case(parent: Node, name: String, start: Vector3, dir: Vector2, kind: String, data: Dictionary) -> void:
	var m := Marker3D.new()
	m.name = name
	m.position = start
	m.set_meta("kind", kind)
	m.set_meta("dir", dir)
	for k in data:
		m.set_meta(k, data[k])
	m.add_to_group("gym_case", true)
	parent.add_child(m)


## Ramp from the low edge (centre of the bottom edge at `low`) up to `high` (centre of the top
## edge on the ground), `rise` metres high, 2.5 m wide, with a vertical back.
static func _ramp(mb: MeshBuilder, mat: Material, low: Vector3, high: Vector3, rise: float) -> void:
	var d := Vector3(high.x - low.x, 0, high.z - low.z).normalized()
	var s := d.cross(Vector3.UP).normalized() * 1.25
	var top := high + Vector3(0, rise, 0)
	var n := (top - low).cross(s).normalized()
	if n.y < 0.0:
		n = -n
	mb.add_quad(mat, low - s, low + s, top + s, top - s, n, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, true)
	mb.add_quad(mat, high - s, high + s, top + s, top - s, d, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, true)
	for k: float in [-1.0, 1.0]:
		var o: Vector3 = s * k
		mb.add_tri(mat, low + o, high + o, top + o, s.normalized() * k, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, true)


static func _tunnel(mb: MeshBuilder, mats: Dictionary, mat: Material, base: Vector3, h: float) -> void:
	for s: float in [-1.0, 1.0]:
		LandmarkBuilder._box(mb, mats.dev_grey, base + Vector3(s * 1.4, 0, 0), Vector3(0.3, h + 0.3, 4.0), Vector2.RIGHT, true)
	LandmarkBuilder._box(mb, mat, base + Vector3(0, h, 0), Vector3(3.1, 0.3, 4.0), Vector2.RIGHT, true)


## Where the town's row of pads goes.
const TOWN_DESTS := ["gym", "zoo", "museum", "range"]


## Teleport pads to the other islands and town, in a row near the way in.
static func _pads(mb: MeshBuilder, parent: Node, mats: Dictionary, map: MapData, at: Vector3, here: String) -> void:
	var k := 0
	for dest in ["gym", "zoo", "museum", "range", "town"]:
		if dest == here:
			continue
		var target := spawn_of(map, dest)
		DevKit.pad(mb, parent, mats, at + Vector3(-k * 3.0, 0, 3.5), Vector3(target.x, target.y, target.z), target.w, dest)
		k += 1


## Where the town's pads go: a row of four beside the bridge approach, behind the ring road,
## on the flattest open ground (vegetation keeps clear of them too).
static func town_pad_spots(map: MapData) -> Array:
	if map.bridges.is_empty():
		return []
	var arrive := spawn_of(map, "town")
	var b: Dictionary = map.bridges[0]
	var d := (Vector2(b.b.x, b.b.z) - Vector2(b.a.x, b.a.z)).normalized()
	var side := Vector2(-d.y, d.x)
	var base := Vector2(arrive.x, arrive.z)
	var best := []
	var best_cost := INF
	for sgn: float in [1.0, -1.0]:
		for back: float in [12.0, 14.0, 17.0, 20.0]:
			var row := []
			var cost := 0.0
			for k in TOWN_DESTS.size():
				var q := base - d * back + side * sgn * (4.5 + k * 2.8)
				var y := map.height_at(q.x, q.y)
				row.append(Vector3(q.x, y, q.y))
				cost += absf(y - arrive.y) + (1.0 - map.normal_at(q.x, q.y).y) * 40.0
				if map.inside_building(q, 1.5) or y < map.sea_level + 0.4 or map.road_clearance(q) < 0.5:
					cost += 100.0
			if cost < best_cost:
				best_cost = cost
				best = row
	return best


## A row of pads in town beside the bridge approach, to the gym, zoo, museum and range.
static func town_pads(map: MapData, mats: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "TownPads"
	var best := town_pad_spots(map)
	if best.is_empty():
		return root
	var mb := MeshBuilder.new()
	var k := 0
	for dest in TOWN_DESTS:
		var t := spawn_of(map, dest)
		DevKit.pad(mb, root, mats, best[k], Vector3(t.x, t.y, t.z), t.w, dest)
		k += 1
	var mi := MeshInstance3D.new()
	mi.name = "TownPadsMesh"
	mi.mesh = mb.commit()
	root.add_child(mi)
	return root


## Foot of the gym's vehicle ramps (they rise towards +x); the gym's quad and pickup are
## parked at the west edge, lined up for the run-up (VehicleSpawns).
static func ramp_spot(map: MapData) -> Vector3:
	var isl := map.island("gym")
	if isl.is_empty():
		return Vector3.INF
	var c: Vector2 = isl.center
	return Vector3(c.x - 8.0, isl.plateau, c.y - 4.0)


## Where the teleport pads drop the player: next to each island's pads (or at the bridge
## start in town). Returns (x, y, z, yaw).
static func spawn_of(map: MapData, kind: String) -> Vector4:
	if kind == "town":
		var b: Dictionary = map.bridges[0] if not map.bridges.is_empty() else {}
		if b.is_empty():
			return Vector4(0, map.height_at(0, 0) + 1.0, 0, 0)
		var a2 := Vector2(b.a.x, b.a.z)
		var d := (Vector2(b.b.x, b.b.z) - a2).normalized()
		var p := a2 - d * 4.0
		return Vector4(p.x, map.height_at(p.x, p.y) + 0.5, p.y, atan2(-d.x, -d.y))
	var isl := map.island(kind)
	var half := map.island_flat_half(isl)
	var p: Vector2 = isl.center + Vector2(half.x - 4.0, half.y - 8.0) + Vector2(-4.0, -2.0)
	return Vector4(p.x, isl.plateau + 0.3, p.y, PI / 2.0)
