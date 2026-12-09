extends SceneTree
## Automated run through the gym islet: every Marker3D in the "gym_case" group is a test case
## (GymBuilder) with what should happen — green/orange cases must work, red ones must not.
## Also checks rolling, swimming and diving.
##   godot --headless --script res://tests/test_gym.gd
## Exits with code 0 when all checks pass, 1 otherwise.

var failures := 0
var player: Player


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	player = main.get_node("Player")
	player.use_device_input = false
	await _frames(30)
	var cases := root.get_tree().get_nodes_in_group("gym_case")
	_check(cases.size() > 10, "gym has test cases (%d)" % cases.size())
	cases.sort_custom(func(a, b): return String(a.name) < String(b.name))
	for m: Node3D in cases:
		await _case(m)
	await _roll_and_water(main)
	print("PASS: 0 failure(s)" if failures == 0 else "FAIL: %d failure(s)" % failures)
	quit(1 if failures else 0)


func _case(m: Node3D) -> void:
	var kind: String = m.get_meta("kind")
	var d2: Vector2 = m.get_meta("dir")
	var expect: bool = m.get_meta("expect")
	var start := m.global_position + Vector3(0, 0.3, 0)
	player.teleport(start, atan2(-d2.x, -d2.y))
	await _frames(20)
	var ok := false
	var detail := ""
	match kind:
		"jump_gap":
			var land_u: float = m.get_meta("land_u")
			var gap: float = m.get_meta("gap")
			var edge := land_u - 1.0 - gap
			_hold(d2, true)
			var guard := 0
			while player.global_position.x < edge - 0.3 and guard < 120:
				await _frames(1)
				guard += 1
			player.jump_input = true
			# fell into the gap = was below the platforms while over the gap
			var fell := false
			var crossed := false
			for i in 80:
				await _frames(1)
				if i == 40:      # hold for a full-height jump
					player.jump_input = false
				var p := player.global_position
				if p.x > edge and p.x < edge + gap and p.y < start.y - 0.65:
					fell = true
				if p.x >= edge + gap + 0.2 and p.y > start.y - 0.65:
					crossed = true
					break
			player.jump_input = false
			_release()
			await _frames(20)
			ok = crossed and not fell
			detail = "crossed %s, fell %s" % [crossed, fell]
		"ledge", "hang":
			var top: float = m.get_meta("top")
			var best := -INF
			_hold(d2, false)
			await _frames(20)
			player.jump_input = true
			for i in 60:
				await _frames(1)
				if i == 12:
					player.jump_input = false
				if kind == "hang" and i == 10:
					_release()
				best = maxf(best, player.global_position.y)
			if kind == "hang":
				var hanging := player.state == Player.State.HANG
				_check(hanging, "%s: grabbed the ledge (state %s)" % [m.name, Player.State.keys()[player.state]])
				if hanging:
					var x0 := player.global_position.x
					player.move_input = Vector2(1, 0)
					await _frames(60)
					_check(player.global_position.x - x0 > 0.5, "%s: shimmies along the ledge (%.2f m)" % [m.name, player.global_position.x - x0])
					player.move_input = Vector2(0, 1)
			for i in 90:
				await _frames(1)
				best = maxf(best, player.global_position.y)
				if player.state == Player.State.GROUND and player.global_position.y > top - 0.3:
					break
			_release()
			await _frames(20)
			ok = best > top - 0.3
			detail = "highest %.2f, top %.2f" % [best, top]
		"vault":
			var beyond: float = m.get_meta("beyond_v")
			_hold(d2, true)
			await _frames(12)
			await _jump()
			await _frames(70)
			_release()
			ok = player.global_position.z < beyond
			detail = "z %.2f, beyond %.2f" % [player.global_position.z, beyond]
		"slope":
			var top: float = m.get_meta("top")
			var best := -INF
			_hold(d2, false)
			for i in 300:
				await _frames(1)
				best = maxf(best, player.global_position.y)
			_release()
			ok = best > top - 0.4
			detail = "highest %.2f, top %.2f" % [best, top]
		"tunnel":
			var beyond: float = m.get_meta("beyond_v")
			player.crouch_input = true
			await _frames(3)
			player.crouch_input = false
			await _frames(5)
			_hold(d2, false)
			await _frames(240)
			_release()
			ok = player.global_position.z < beyond
			detail = "z %.2f, beyond %.2f (crouching %s)" % [player.global_position.z, beyond, player.crouching]
			if player.crouching:      # stand up again for the next case
				player.teleport(start, 0.0)
		"ladder":
			var top: float = m.get_meta("top")
			var best := -INF
			_hold(d2, false)
			for i in 400:
				await _frames(1)
				best = maxf(best, player.global_position.y)
				if player.state == Player.State.GROUND and player.global_position.y > top - 0.3:
					break
			_release()
			await _frames(30)
			ok = best > top - 0.3
			detail = "highest %.2f, top %.2f" % [best, top]
	_check(ok == expect, "%s: %s (%s)" % [m.name, ("works" if expect else "is impossible"), detail])


func _roll_and_water(main: Node) -> void:
	var gym: Node3D = main.find_child("Gym", true, false)
	var map := MapData.new()
	map.load_dir("res://data/espargos")
	var isl := map.island("gym")
	# roll on the gym floor
	var c: Vector2 = isl.center
	player.teleport(Vector3(c.x + 20.0, isl.plateau + 0.3, c.y + 12.0), 0.0)
	await _frames(20)
	_hold(Vector2(1, 0), true)
	await _frames(40)
	player.crouch_input = true
	await _frames(2)
	player.crouch_input = false
	await _frames(5)
	_check(player.state == Player.State.SLIDE, "crouch while sprinting slides (state %s)" % Player.State.keys()[player.state])
	await _frames(150)
	_release()
	await _frames(10)
	_check(player.state == Player.State.GROUND and not player.crouching, "the slide ends standing")
	# deep water south of the gym
	# (the shore and the sea bed are irregular: look for 4+ m of water off the south side)
	var p := c + Vector2(0, isl.radii.y + 40.0)
	for k in 60:
		var q: Vector2 = c + Vector2.from_angle(PI * (0.2 + 0.6 * (k % 10) / 9.0)) * (isl.radii.y + 35.0 + 6.0 * (k / 10))
		if map.sea_level - map.height_at(q.x, q.y) > 4.5:
			p = q
			break
	_check(map.sea_level - map.height_at(p.x, p.y) > 4.0, "deep water for the swim test (%.1f m)" % (map.sea_level - map.height_at(p.x, p.y)))
	player.teleport(Vector3(p.x, map.sea_level - 0.5, p.y), 0.0)
	await _frames(120)
	_check(player.state == Player.State.SWIM, "swims in deep water (state %s)" % Player.State.keys()[player.state])
	_check(absf(player.global_position.y - (map.sea_level - player.float_depth)) < 0.3,
		"floats at the surface (y %.2f)" % player.global_position.y)
	var x0 := player.global_position
	_hold(Vector2(0, -1), false)
	await _frames(90)
	_release()
	_check(_flat(player.global_position - x0) > 2.5, "swims forward (%.1f m)" % _flat(player.global_position - x0))
	player.crouch_input = true
	await _frames(2)
	player.crouch_input = false
	_check(player.state == Player.State.DIVE, "C dives")
	player.crouch_input = true
	await _frames(90)
	player.crouch_input = false
	var deep := player.global_position.y
	_check(deep < map.sea_level - 2.5, "sinks while diving (y %.2f)" % deep)
	_check(player.oxygen < player.max_oxygen, "uses air under water (%.1f s left)" % player.oxygen)
	player.jump_input = true
	await _frames(240)
	player.jump_input = false
	await _frames(30)
	_check(player.state == Player.State.SWIM, "Space brings the player back to the surface (state %s)" % Player.State.keys()[player.state])
	# swim back to the island and walk out
	# a spot just off the beach, swimming straight at the island centre
	var off := c + Vector2(0, isl.radii.y + 8.0)
	for r in range(0, 120, 2):
		var q := c + Vector2(0, isl.radii.y * 0.8 + r)
		if map.sea_level - map.height_at(q.x, q.y) > 1.6:
			off = q + Vector2(0, 4.0)
			break
	player.teleport(Vector3(off.x, map.sea_level - 0.5, off.y), 0.0)
	await _frames(30)
	_hold(Vector2(0, -1), false)
	await _frames(600)
	_release()
	await _frames(20)
	_check(player.state == Player.State.GROUND and player.global_position.y > map.sea_level,
		"swims to the beach and walks out (state %s, y %.2f)" % [Player.State.keys()[player.state], player.global_position.y])


func _hold(dir: Vector2, sprint: bool) -> void:
	var b := player.camera_rig.yaw_basis()
	var d := Vector3(dir.x, 0, dir.y).normalized()
	player.move_input = Vector2(d.dot(b.x), d.dot(-b.z))
	player.sprint_input = sprint


func _release() -> void:
	player.move_input = Vector2.ZERO
	player.sprint_input = false


func _jump() -> void:
	player.jump_input = true
	await _frames(12)
	player.jump_input = false


func _flat(v: Vector3) -> float:
	return Vector2(v.x, v.z).length()


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1
