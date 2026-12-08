extends SceneTree
## v0.16.2 shots (needs a display): the weapon stats card (bottom right), people walking
## forwards, tracers and blood when shooting someone, the pool under the body, the WASTED body
## on the ground. Checks: hospital bill, bail damage, death under 1 HP, clip / reserve HUD.
##   godot --display-driver x11 --disable-vsync --resolution 1600x900 --script res://tests/capture_v16c.gd -- <out_dir>

var out_dir := "user://v16c"
var main: Node3D
var player: Player
var cam: Camera3D
var fails := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	TrafficManager.in_scripts = true
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	player = main.get_node("Player")
	player.use_device_input = false
	# no police here (they'd come for the killing; see capture_v17.gd)
	var w := main.get_node_or_null("Wanted")
	if w:
		w.free()
	main.get_node("HUD/Help").visible = false
	cam = Camera3D.new()
	cam.fov = 40.0
	main.add_child(cam)
	await _frames(240)
	var st := player.stats
	st.god_mode = true
	st.give_weapon("assault_rifle", 120)
	st.set_weapon("assault_rifle")
	await _frames(40)
	_check(GameHud.ammo_text(st) == "30 / 90", "HUD clip / reserve (%s)" % GameHud.ammo_text(st))
	_check(WeaponStats.rows_for("assault_rifle").size() >= 6, "weapon stats rows")
	var card: WeaponStats = main.find_children("*", "WeaponStats", true, false)[0]
	await _frames(30)
	_check(not card.visible, "no stats card with the wheel closed")
	var wheel: WeaponWheel = main.find_children("*", "WeaponWheel", true, false)[0]
	wheel.open_wheel()
	for i in 40:
		await process_frame
	_check(card.visible, "the stats card shows with the weapon wheel open")
	await _shot("01_weapon_stats")
	wheel.close_wheel(false)

	# people walk facing the way they go
	var ped: Pedestrian = null
	var pd := 1e9
	for n in main.get_tree().get_nodes_in_group("pedestrians"):
		var p := n as Pedestrian
		if p and p.mode == Pedestrian.Mode.WALK and p.velocity.length() > 0.5:
			var d := p.global_position.distance_to(player.global_position)
			if d < pd:
				pd = d
				ped = p
	if ped:
		var v := Vector3(ped.velocity.x, 0, ped.velocity.z).normalized()
		# the mannequin's own front is +z of the gltf root
		var front: Vector3 = (ped.model.get_child(0) as Node3D).global_basis.z
		front.y = 0.0
		_check(front.normalized().dot(v) > 0.7, "pedestrian faces where it walks (dot %.2f)" % front.normalized().dot(v))
		var side := v.cross(Vector3.UP)
		_look(ped.global_position + side * 3.0 + v * 2.0 + Vector3.UP * 1.3, ped.global_position + Vector3.UP * 0.9)
		await _frames(3)
		await _shot("02_ped_walking")
		cam.current = false
		# shoot them: tracers and blood
		player.teleport(ped.global_position - v * 7.0 + side * 2.0, 0.0)
		await _frames(20)
		var aim := ped.global_position + Vector3.UP * 1.1 - (player.global_position + Vector3.UP * 1.55)
		player.camera_rig.yaw_node.rotation.y = atan2(-aim.x, -aim.z)
		# aim at them even on a slope
		player.camera_rig.pitch_node.rotation.x = atan2(aim.y, Vector2(aim.x, aim.z).length())
		player.lock_input = true
		await _frames(30)
		player.attack_input = true
		await _frames(5)
		await _shot("03_tracers")
		await _frames(20)
		player.attack_input = false
		player.lock_input = false
		await _frames(10)
		_check(ped.health < Pedestrian.MAX_HEALTH, "the burst hurt them (%.0f)" % ped.health)
		# finish them (a knocked-down survivor first gets back up)
		var wait := 0
		while not ped.is_dead() and wait < 600:
			if not ped.is_down():
				ped.take_hit(500.0, player, "bullet")
			await _frames(10)
			wait += 10
		await _frames(50)
		_look(ped.global_position + Vector3(2.2, 2.4, 2.2), ped.global_position)
		await _frames(3)
		await _shot("04_blood")
		await _frames(400)
		_look(ped.global_position + Vector3(2.2, 2.6, 2.2), ped.global_position)
		await _frames(3)
		await _shot("05_blood_pool")
		cam.current = false
		var pools := 0
		for d in main.find_children("*", "Decal", true, false):
			if (d as Decal).size.x > 1.2 and (d as Node3D).global_position.distance_to(ped.global_position) < 2.5:
				pools += 1
		_check(pools == 1, "one blood pool under the body (%d)" % pools)
		var bundles := 0
		for p: Pickup in main.get_tree().get_nodes_in_group("pickups"):
			if p.kind == "cash" and p.global_position.distance_to(ped.global_position) < 3.0:
				bundles += 1
		_check(bundles >= 1, "the body dropped cash (%d bundles)" % bundles)
		var pool_node: Decal = ped._pool
		ped._body_t = Pedestrian.BODY_LIFE + 1.0
		await _frames(5)
		_check(not is_instance_valid(ped) and not is_instance_valid(pool_node), "the body and its pool go after a while")
	else:
		_check(false, "found a walking pedestrian")

	# hospital bill: $100, never more than half
	_check(PlayerStats.hospital_bill(500) == 100 and PlayerStats.hospital_bill(60) == 30 and PlayerStats.hospital_bill(0) == 0, "hospital bill")
	# under 1 HP is dead
	st.god_mode = false
	st.set_health(0.5)
	_check(st.is_dead(), "0.5 HP counts as dead")
	await _frames(150)
	var b := player.global_position
	_look(b + Vector3(3.0, 0.8, 0.5), b + Vector3.UP * 0.2)
	await _frames(3)
	await _shot("06_wasted_body")
	cam.current = false
	await _frames(400)
	print("fails=", fails)
	quit(1 if fails > 0 else 0)


func _check(ok: bool, what: String) -> void:
	print("[%s] %s" % ["ok" if ok else "FAIL", what])
	if not ok:
		fails += 1


func _look(from: Vector3, at: Vector3) -> void:
	cam.current = true
	cam.look_at_from_position(from, at)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png(out_dir.path_join(name + ".png"))
	print("[shot] ", name)
