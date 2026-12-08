extends SceneTree
## Screenshots for v0.18: the bigger HUD with the weapon's colour, the class wheel, the swap
## prompt, the nightstick in hand, the player seated in the (bigger) cars, a cop with the
## nightstick at one star.
##   godot --display-driver x11 --resolution 1600x900 --script res://tests/capture_v18.gd -- <outdir>

var main: Node3D
var player: Player
var cam: Camera3D
var out_dir := "user://captures"


func _initialize() -> void:
	TrafficManager.in_scripts = true
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	player = main.get_node("Player")
	player.use_device_input = false
	cam = Camera3D.new()
	main.add_child(cam)
	await _frames(120)
	var st := player.stats
	st.god_mode = true
	(main.get_node("Wanted") as Node).set_physics_process(false)
	st.give_weapon("pistol", 68)
	st.give_weapon("assault_rifle", 120)
	st.give_weapon("grenade", 4)
	st.give_weapon("nightstick", 1)
	st.set_weapon("pistol")
	await _frames(30)
	await _shot("v18_hud")
	var wheel: WeaponWheel = main.get_node("HUD/WeaponWheel")
	wheel.open_wheel()
	wheel.point(WeaponWheel.slot_direction("thrown") * 100.0)
	for i in 30:
		await process_frame
	await _shot("v18_wheel")
	wheel.close_wheel(false)
	await _frames(10)
	# a swap prompt: a molotov while carrying the grenade
	var fwd := -player.model.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var pk := Pickup.make("molotov", 4, 0.0)
	main.add_child(pk)
	pk.global_position = player.global_position + fwd * 3.0
	await _frames(10)
	player.teleport(pk.global_position, player.model.rotation.y)
	await _frames(40)
	await _shot("v18_swap_prompt")
	# the nightstick in hand, mid swing
	st.set_weapon("nightstick")
	player.teleport(player.global_position + fwd * 4.0, player.model.rotation.y)
	await _frames(30)
	var side := player.model.global_basis.x
	_look(player.global_position + side * 2.6 + fwd * 0.8 + Vector3.UP * 1.5, player.global_position + Vector3.UP * 1.1)
	await _frames(3)
	await _shot("v18_nightstick")
	player.attack_input = true
	await _frames(3)
	player.attack_input = false
	await _frames(14)
	await _shot("v18_nightstick_swing")
	cam.current = false
	# seated in each car, seen from the side
	for id in ["nakato_hilo", "nakato_aluguer", "duna_cruiser", "nakato_dynamo"]:
		var v := _nearest(id)
		if v == null:
			continue
		player.teleport(v.door_spot().origin + Vector3.UP * 0.3, 0.0)
		await _frames(10)
		player.use_input = true
		await _frames(3)
		player.use_input = false
		for f in 400:
			await physics_frame
			if player.state == Player.State.DRIVE:
				break
		await _frames(30)
		var b := v.global_basis
		_look(v.global_position - b.x * 4.2 + Vector3.UP * 1.6 - b.z * 0.4, v.global_position + Vector3.UP * 1.2 - b.z * 0.4)
		await _frames(3)
		await _shot("v18_seated_%s" % id)
		cam.current = false
		player.use_input = true
		await _frames(3)
		player.use_input = false
		for f in 300:
			await physics_frame
			if player.state == Player.State.GROUND:
				break
	# a cop at one star, nightstick out
	(main.get_node("Wanted") as Node).set_physics_process(true)
	st.set_wanted(1)
	var t := 0
	var w: Wanted = main.get_node("Wanted")
	while w.cops.is_empty() and t < 900:
		await _frames(10)
		t += 10
	if not w.cops.is_empty():
		var cop: Police = w.cops[0]
		fwd = -player.camera_rig.camera.global_basis.z
		fwd.y = 0.0
		cop.global_position = player.global_position + fwd.normalized() * 6.0
		cop.reset_physics_interpolation()
		player.move_input = Vector2(0, -1)
		player.sprint_input = true
		await _frames(40)
		await _shot("v18_cop_nightstick")
	quit()


func _nearest(id: String) -> Vehicle:
	var best: Vehicle = null
	var bd := INF
	for n in get_nodes_in_group("vehicles"):
		var v := n as Vehicle
		if v and v.model_id == id and not v.has_meta("traffic"):
			var d := v.global_position.distance_to(player.global_position)
			if d < bd:
				bd = d
				best = v
	return best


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
