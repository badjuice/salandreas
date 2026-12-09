extends SceneTree
## Headless smoke test for the on-foot controller on the real map.
##   godot --headless --script res://tests/test_player.gd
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
	await _frames(90)

	_check(player.is_on_floor(), "player stands on the ground after spawning")
	var ground := _ground_y()
	_check(absf(player.global_position.y - ground) < 0.5,
		"player is at ground height (y=%.2f, ground=%.2f)" % [player.global_position.y, ground])

	# jog forward
	var start := player.global_position
	player.move_input = Vector2(0, 1)
	await _frames(120)
	var jog_dist := _flat(player.global_position - start)
	_check(jog_dist > player.jog_speed * 1.7 and jog_dist < player.jog_speed * 2.1, "jog 2 s covers ~%.1f m (got %.2f)" % [player.jog_speed * 2.0, jog_dist])
	_check(absf(player.horizontal_speed() - player.jog_speed) < 0.6,
		"jog speed ~%.1f (got %.2f)" % [player.jog_speed, player.horizontal_speed()])

	# sprint
	player.sprint_input = true
	await _frames(90)
	_check(absf(player.horizontal_speed() - player.sprint_speed) < 0.8,
		"sprint speed ~%.1f (got %.2f)" % [player.sprint_speed, player.horizontal_speed()])
	player.sprint_input = false

	# walk
	player.walk_input = true
	await _frames(90)
	_check(absf(player.horizontal_speed() - player.walk_speed) < 0.4,
		"walk speed ~%.1f (got %.2f)" % [player.walk_speed, player.horizontal_speed()])
	player.walk_input = false

	# strafe right relative to camera: the model should turn to face the movement
	player.move_input = Vector2(1, 0)
	await _frames(60)
	var facing := -player.model.global_basis.z
	var right := player.camera_rig.yaw_basis().x
	_check(facing.dot(right) > 0.9, "character turns to face strafe direction (dot %.2f)" % facing.dot(right))

	# stop
	player.move_input = Vector2.ZERO
	await _frames(40)
	_check(player.horizontal_speed() < 0.05, "player stops when input released")

	# jump in place (hold button)
	var y0 := player.global_position.y
	var peak := y0
	var left_ground := false
	var landed := false
	player.jump_input = true
	for i in 120:
		await physics_frame
		peak = maxf(peak, player.global_position.y)
		if not player.is_on_floor():
			left_ground = true
		elif left_ground:
			landed = true
			break
	player.jump_input = false
	_check(left_ground, "jump leaves the ground")
	_check(peak - y0 > 0.9 and peak - y0 < 1.4, "full jump height ~%.1f m (got %.2f)" % [player.jump_height, peak - y0])
	_check(landed, "player lands again after jumping")

	# short hop: tap jump
	await _frames(30)
	y0 = player.global_position.y
	peak = y0
	player.jump_input = true
	await _frames(3)
	player.jump_input = false
	for i in 90:
		await physics_frame
		peak = maxf(peak, player.global_position.y)
	_check(peak - y0 < 0.75, "tapping jump gives a lower hop (got %.2f)" % (peak - y0))

	# curb: from the spawn (middle of a major road with sidewalks) walk sideways onto the sidewalk
	var spawn: Marker3D = main.get_node("World/PlayerSpawn")
	player.teleport(spawn.global_position + Vector3.UP * 0.2, spawn.global_rotation.y)
	await _frames(30)
	var side_start := player.global_position
	var stood_on_sidewalk := false
	player.move_input = Vector2(1, 0)
	for i in 150:
		await physics_frame
		for c in player.get_slide_collision_count():
			var col := player.get_slide_collision(c)
			if col.get_collider() and col.get_collider().name == "SidewalkCollision" and col.get_normal().y > 0.7:
				stood_on_sidewalk = true
	player.move_input = Vector2.ZERO
	var side_dist := _flat(player.global_position - side_start)
	_check(side_dist > 9.0, "walks sideways off the road without getting stuck at the curb (%.1f m)" % side_dist)
	_check(stood_on_sidewalk, "stepped up onto the raised sidewalk on the way")

	# animation tree present and in a valid state
	var tree: AnimationTree = player.get_node_or_null("AnimationTree")
	_check(tree != null and tree.active, "animation tree is active")
	if tree:
		var state: StringName = tree.get("parameters/playback").get_current_node()
		_check(state in [&"move", &"land"], "animation back on the ground state (%s)" % state)
	_check(player.weapon_holder != null, "weapon holder attached to right hand")

	# fists: stance, punch, kick, dodge
	player.move_input = Vector2.ZERO
	await _frames(30)
	player.lock_input = true
	await _frames(20)
	_check(player.locked_on, "RMB: fighting stance")
	var cam_fwd := -player.camera_rig.yaw_basis().z
	_check((-player.model.global_basis.z).dot(cam_fwd) > 0.95, "stance faces where the camera looks")
	player.attack_input = true
	await _frames(3)
	player.attack_input = false
	_check(player.state == Player.State.PUNCH, "LMB: punch")
	await _frames(40)
	_check(player.state == Player.State.GROUND and player.locked_on, "back in the stance after the punch")
	# 3-hit combo: jab, cross, hook; pressed in time each one chains, the hook is last
	var hits := []
	var dummy := StaticBody3D.new()
	var dcs := CollisionShape3D.new()
	var dbox := BoxShape3D.new()
	dbox.size = Vector3(0.6, 1.8, 0.6)
	dcs.shape = dbox
	dummy.add_child(dcs)
	root.add_child(dummy)
	dummy.global_position = player.global_position + (-player.model.global_basis.z) * 1.3 + Vector3.UP * 0.9
	# only hits on the dummy (someone else standing in reach would add their own)
	var on_hit := func(c: Object, _dmg: float, kind: String) -> void:
		if c == dummy:
			hits.append(kind)
	player.melee_hit.connect(on_hit)
	await _frames(60)      # let the window from the punch above run out
	var seq := []
	for k in 3:
		player.attack_input = true
		await _frames(3)
		player.attack_input = false
		seq.append(player._move.get("combo", -1))
		await _frames(40)
	_check(seq == [0, 1, 2], "LMB x3: jab, cross, hook (%s)" % [seq])
	_check(hits.size() == 3 and hits[2] == "hook", "the third hit is the heavy hook (%s)" % [hits])
	await _frames(60)
	player.attack_input = true
	await _frames(3)
	player.attack_input = false
	_check(player._move.get("combo", -1) == 0, "after a pause the combo starts over")
	await _frames(40)
	player.melee_hit.disconnect(on_hit)
	dummy.queue_free()
	player.use_input = true
	await _frames(3)
	player.use_input = false
	_check(player.state == Player.State.KICK, "F in the stance: kick")
	await _frames(80)
	_check(player.state == Player.State.GROUND, "kick finishes")
	var before := player.global_position
	player.move_input = Vector2(1, 0)
	player.jump_input = true
	await _frames(3)
	player.jump_input = false
	_check(player.state == Player.State.ROLL, "Space in the stance: dodge")
	await _frames(40)
	_check(_flat(player.global_position - before) > 2.0, "dodge moves sideways (%.1f m)" % _flat(player.global_position - before))
	player.move_input = Vector2.ZERO
	player.lock_input = false
	await _frames(20)
	_check(not player.locked_on, "releasing RMB leaves the stance")

	# health: falls hurt, drowning hurts, death and respawn
	var hp := player.stats.health
	player.stats.damage(30.0)
	_check(is_equal_approx(player.stats.health, hp - 30.0), "damage takes health")
	player.stats.set_armor(50.0)
	player.stats.damage(20.0)
	_check(is_equal_approx(player.stats.armor, 30.0) and is_equal_approx(player.stats.health, hp - 30.0), "armour soaks damage first")
	player.stats.damage(10.0, "drown")
	_check(is_equal_approx(player.stats.health, hp - 40.0), "drowning bypasses armour")
	player.stats.set_health(0.0)
	await _frames(5)
	_check(player.state == Player.State.DEAD, "zero health: dead")
	player.respawn(player.global_position + Vector3.UP)
	await _frames(30)
	_check(player.state != Player.State.DEAD and player.stats.health == 100.0, "respawn brings full health")

	# punching on the move (Vice City): jogging, LMB throws a jab over the upper body and the
	# player keeps going
	player.stats.set_weapon("fists")
	await _frames(60)
	player.teleport(spawn.global_position + Vector3.UP * 0.2, spawn.global_rotation.y)
	await _frames(30)
	player.move_input = Vector2(1, 0)
	await _frames(40)
	var v0 := player.horizontal_speed()
	_check(v0 > 3.0, "jogging before the punch (%.1f m/s, state %s)" % [v0, Player.State.keys()[player.state]])
	player.attack_input = true
	await _frames(2)
	player.attack_input = false
	await _frames(8)
	var at: AnimationTree = player.find_child("AnimationTree", true, false)
	_check(player.state == Player.State.GROUND and bool(at.get("parameters/move/run_punch_jab/active")),
		"LMB while jogging: a jab on the move (state %s)" % Player.State.keys()[player.state])
	_check(player.horizontal_speed() > v0 * 0.7, "still moving while punching (%.1f of %.1f m/s)" % [player.horizontal_speed(), v0])
	await _frames(30)
	player.attack_input = true
	await _frames(2)
	player.attack_input = false
	await _frames(6)
	_check(bool(at.get("parameters/move/run_punch_cross/active")), "the next one is a cross")
	player.move_input = Vector2.ZERO
	await _frames(30)

	print("\n%s: %d failure(s)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _flat(v: Vector3) -> float:
	return Vector2(v.x, v.z).length()


func _ground_y() -> float:
	var space := player.get_world_3d().direct_space_state
	var from := player.global_position + Vector3.UP * 5.0
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 50.0, 1)
	var hit := space.intersect_ray(q)
	return hit.position.y if hit else NAN


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1
