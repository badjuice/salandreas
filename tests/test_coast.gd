extends SceneTree
## Headless checks for the coast: walking into the sea from the beaches ends up swimming,
## the port jetties are walkable (and their railings hold), running off the quay ends up swimming,
## and the HUD knows the ring road and the port.
##   godot --headless --script res://tests/test_coast.gd
## Exits with code 0 when all checks pass, 1 otherwise.

var failures := 0
var player: Player
var map: MapData


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	map = MapData.new()
	map.load_dir("res://data/espargos")
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	player = main.get_node("Player")
	player.use_device_input = false
	await _frames(30)
	_check(not map.coast_loop.is_empty() and not map.port.is_empty(), "map has a coastline and a port")

	# 1. beaches: run into the sea from the widest beaches of each side
	var sides := {}
	for q in map.coast_loop:
		var side := "x+" if q.normal.x > 0.7 else ("x-" if q.normal.x < -0.7 else ("z+" if q.normal.y > 0.7 else "z-"))
		if q.port < 0.01 and (not sides.has(side) or q.shore - q.beach > sides[side].shore - sides[side].beach):
			sides[side] = q
	for side in sides:
		var q: Dictionary = sides[side]
		var p: Vector2 = q.pos + q.normal * (q.beach + 2.0)
		player.teleport(Vector3(p.x, map.height_at(p.x, p.y) + 0.5, p.y), 0.0)
		await _frames(20)
		await _walk(q.normal, 8.0, true)
		var at := Vector2(player.global_position.x, player.global_position.z)
		var depth := map.sea_level - map.height_at(at.x, at.y)
		_check(player.state == Player.State.SWIM and player.global_position.y > map.sea_level - player.float_depth - 0.3,
			"beach %s: wades in and swims at the surface (water %.1f m deep, state %s)" % [side, depth, Player.State.keys()[player.state]])
		_check(at.distance_to(p) > 3.0, "beach %s: can walk down to the water (%.1f m)" % [side, at.distance_to(p)])

	# 2. jetties: walk out to the end, then sideways into the railing
	var H: float = map.port.height
	var T: Vector2 = map.port.tangent
	var N: Vector2 = map.port.normal
	for ju: float in PortBuilder.JETTIES:
		var p: Vector2 = map.port.quay_mid + T * ju - N * 3.0
		player.teleport(Vector3(p.x, H + 0.5, p.y), 0.0)
		await _frames(20)
		await _walk(N, 7.0, true)
		var at := Vector2(player.global_position.x, player.global_position.z)
		var out: float = (at - map.port.quay_mid).dot(N)
		_check(out > PortBuilder.JETTY_LEN - 3.0 and player.global_position.y > H - 0.6,
			"jetty at %+.0f m: walked out to the end on the deck (%.1f m out, y=%.2f)" % [ju, out, player.global_position.y])
		await _walk(T, 2.0, false)
		_check(player.global_position.y > H - 0.6, "jetty at %+.0f m: railing keeps the player on the deck" % ju)

	# 3. the quay between the jetties has no railing (like GTA): running off it drops the player
	# into the sea, swimming at the surface
	var mid_u: float = (PortBuilder.JETTIES[0] + PortBuilder.JETTIES[1]) * 0.5
	var pq: Vector2 = map.port.quay_mid + T * mid_u - N * 4.0
	player.teleport(Vector3(pq.x, H + 0.5, pq.y), 0.0)
	await _frames(20)
	await _walk(N, 4.0, true)
	_check(player.state == Player.State.SWIM and player.global_position.y > map.sea_level - player.float_depth - 0.3,
		"running off the quay lands in the sea, swimming (y=%.2f, state %s)" % [player.global_position.y, Player.State.keys()[player.state]])

	# 4. from the water: swim back to the quay, Space jumps up and grabs the edge (2 m above
	# the water), W climbs onto it
	player.move_input = Vector2.ZERO
	await _frames(30)
	var b2 := player.camera_rig.yaw_basis()
	var back := Vector3(-N.x, 0, -N.y)
	player.move_input = Vector2(back.dot(b2.x), back.dot(-b2.z))
	for i in 600:
		await physics_frame
		var at2 := Vector2(player.global_position.x, player.global_position.z)
		if (at2 - map.port.quay_mid).dot(N) < 0.55:
			break
	player.jump_input = true
	await _frames(3)
	player.jump_input = false
	await _frames(10)
	_check(player.state in [Player.State.HANG, Player.State.CLIMB_UP], "Space in the water by the quay: grabs the edge (state %s)" % Player.State.keys()[player.state])
	player.move_input = Vector2(0, 1)
	for i in 90:
		await _frames(1)
		if player.state == Player.State.GROUND:
			break        # up: let go of W (held on, it walks wherever the camera faces, maybe off the edge again)
	player.move_input = Vector2.ZERO
	await _frames(20)
	_check(player.global_position.y > H - 0.3 and player.state == Player.State.GROUND,
		"climbs out of the water onto the quay (y=%.2f, quay %.2f)" % [player.global_position.y, H])

	# 4. location names
	var info: LocationInfo = main.find_children("LocationInfo", "LocationInfo", true, false)[0]
	var ring_pt: Vector2 = map.coast_loop[map.coast_loop.size() / 3].pos
	_check(info.street_at(ring_pt) == "Avenida Marginal", "ring road is named (%s)" % info.street_at(ring_pt))
	_check(info.zone_at(map.port.center) == "Porto de Pesca", "port zone is named (%s)" % info.zone_at(map.port.center))

	print("PASS: 0 failure(s)" if failures == 0 else "FAIL: %d failure(s)" % failures)
	quit(1 if failures else 0)


## Walk (or sprint) along a world direction for `seconds`.
func _walk(dir: Vector2, seconds: float, sprint: bool) -> void:
	var b := player.camera_rig.yaw_basis()
	var d := Vector3(dir.x, 0, dir.y).normalized()
	player.move_input = Vector2(d.dot(b.x), d.dot(-b.z))
	player.sprint_input = sprint
	await _frames(int(seconds * 60))
	player.move_input = Vector2.ZERO
	player.sprint_input = false
	await _frames(20)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1
