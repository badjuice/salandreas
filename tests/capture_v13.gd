extends SceneTree
## v0.13 (needs a display): the coloured skin, the speed vault (hands on the wall, legs over
## to the side), a high dive into the sea, climbing out of the water, the gym stairs, and the
## ragdoll after a tall fall getting back up.
##   godot --display-driver x11 --disable-vsync --resolution 1600x900 --script res://tests/capture_v13.gd -- <out_dir>

var out_dir := "user://v13"
var main: Node3D
var player: Player
var map: MapData
var cam: Camera3D


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run.call_deferred()


func _run() -> void:
	map = MapData.new()
	map.load_dir("res://data/espargos")
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	player = main.get_node("Player")
	player.use_device_input = false
	cam = Camera3D.new()
	cam.fov = 55.0
	main.add_child(cam)
	await _frames(60)

	# 1. skins
	var gym := map.island("gym")
	var gc := Vector3((gym.center as Vector2).x, float(gym.plateau), (gym.center as Vector2).y)
	player.teleport(gc + Vector3(0, 0.3, 6.0), 0.0)
	await _frames(40)
	for skin in ["classic", "colours"]:
		player.set_skin(skin)
		var c := player.global_position + Vector3.UP * 1.0
		_look(c + Vector3(1.6, 0.4, -2.6), c)
		await _frames(6)
		await _shot("01_skin_%s" % skin)

	# 2. vault over the 1 m thin wall: a few frames from the side
	var vault := _case("vault_1_00")
	if vault:
		player.teleport(vault.global_position + Vector3(0, 0.3, 0), 0.0)
		await _frames(20)
		var d := Vector3(0, 0, -1)
		var side := Vector3(1, 0, 0)
		var c := vault.global_position + d * 2.4 + Vector3.UP * 1.0
		_look(c + side * 5.0 + Vector3.UP * 0.6 - d * 0.4, c)
		player.move_input = Vector2(0, 1)
		player.sprint_input = true
		for f in 80:
			await physics_frame
			if f == 12:
				player.jump_input = true
			if f == 14:
				player.jump_input = false
			if player.state == Player.State.VAULT:
				var t := player._t / player.vault_time
				for k: float in [0.2, 0.45, 0.7]:
					var key := "v%d" % roundi(k * 100)
					if absf(t - k) < 0.04 and not has_meta(key):
						set_meta(key, true)
						await _shot("02_vault_%02d" % roundi(k * 100))
		player.move_input = Vector2.ZERO
		player.sprint_input = false
		await _frames(30)

	# 3. stairs: walking up the 27 cm flight, from the side
	var st := _case("stairs_27")
	if st:
		player.teleport(st.global_position + Vector3(0, 0.3, 0), 0.0)
		await _frames(20)
		var c := st.global_position + Vector3(0, 1.4, -2.8)
		_look(c + Vector3(5.5, 0.8, 0.0), c)
		player.walk_input = true
		player.move_input = Vector2(0, 1)
		await _frames(70)
		await _shot("03_stairs_a")
		await _frames(25)
		await _shot("03_stairs_b")
		player.move_input = Vector2.ZERO
		player.walk_input = false
		await _frames(20)

	# 4. high dive: 16 m above deep water, running off
	var sea := _deep_water(6.0)
	player.teleport(sea + Vector3(0, 16.0, 0), 0.0)
	player.velocity = Vector3(0, 0, -3.0)
	var shots := {32: "04a_dive_falling", 44: "04b_dive_head_first"}
	for f in 50:
		await physics_frame
		var c := player.global_position + Vector3.UP * 0.6
		_look(c + Vector3(6.5, 1.0, 0.0), c)
		if shots.has(f):
			await _shot(shots[f])
	for f in 20:
		await physics_frame
	_look(player.global_position + Vector3(5.0, 1.0, 1.0), player.global_position)
	await _frames(2)
	await _shot("04c_dive_under")
	cam.current = false
	await _frames(200)

	# 5. climbing out of the water onto the quay
	var port: Dictionary = map.port
	var N: Vector2 = port.normal
	var T: Vector2 = port.tangent
	var mid_u: float = (PortBuilder.JETTIES[0] + PortBuilder.JETTIES[1]) * 0.5
	var w: Vector2 = (port.quay_mid as Vector2) + T * mid_u + N * 2.5
	player.teleport(Vector3(w.x, map.sea_level - 1.0, w.y), 0.0)
	await _frames(60)
	player.camera_rig.snap_behind(atan2(N.x, N.y))
	await _frames(10)
	var b := player.camera_rig.yaw_basis()
	var into := Vector3(-N.x, 0, -N.y)
	player.move_input = Vector2(into.dot(b.x), into.dot(-b.z))
	await _frames(70)
	player.jump_input = true
	await _frames(3)
	player.jump_input = false
	var c2 := Vector3(w.x, map.sea_level + 1.0, w.y)
	var sd := Vector3(T.x, 0, T.y)
	for f in 60:
		await physics_frame
		if f == 8:
			_look(c2 + sd * 4.5 + Vector3(N.x, 0, N.y) * 2.5 + Vector3.UP * 0.8, c2)
			await _shot("05_climb_out_of_water")
	player.move_input = Vector2.ZERO
	cam.current = false
	await _frames(30)

	# 6. tall fall: ragdoll, then getting up (the game's own follow camera)
	cam.current = false
	var spawn: Marker3D = main.get_node("World/PlayerSpawn")
	player.teleport(spawn.global_position + Vector3.UP * 13.0, spawn.global_rotation.y)
	for f in 260:
		await physics_frame
		if player.state == Player.State.RAGDOLL and not has_meta("rd"):
			set_meta("rd", f)
		if has_meta("rd"):
			var k: int = f - int(get_meta("rd"))
			var h := player.global_position + Vector3.UP * 0.4
			if k == 40:
				await _shot("06a_ragdoll")
			if k == 130:
				await _shot("06b_getting_up")
	print("done")
	quit()


func _case(name: String) -> Marker3D:
	for m in root.get_tree().get_nodes_in_group("gym_case"):
		if String(m.name) == name:
			return m as Marker3D
	return null


func _deep_water(depth: float) -> Vector3:
	for r in range(0, map.rows, 3):
		for c in range(0, map.cols, 3):
			var x := map.origin.x + c * map.step
			var z := map.origin.y + r * map.step
			var p := Vector2(x, z)
			if map.sea_level - map.h(c, r) > depth and map.contains(p, 30.0) and not map.near_bridge(p, 20.0) and not map.in_port(p, 20.0):
				return Vector3(x, map.sea_level, z)
	return Vector3.ZERO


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
