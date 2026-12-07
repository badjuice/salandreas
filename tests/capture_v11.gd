extends SceneTree
## Vehicles (needs a display): each model parked, its badge, the GTA enter sequence (walk up,
## open, get in, shut), driving with the chase camera, bike and quad, bailing out, a car sunk
## in the sea, the spawn pins on the museum's scale model.
##   godot --display-driver x11 --disable-vsync --script res://tests/capture_v11.gd -- <out_dir>

var out_dir := "user://v11"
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
	cam.fov = 60.0
	main.add_child(cam)
	await _frames(60)
	# every model where it's parked: 3/4 front and the badge on the back
	var done := {}
	for v: Vehicle in main.get("vehicles").get_children():
		if done.has(v.model_id):
			continue
		done[v.model_id] = true
		player.teleport(v.global_position + v.global_basis.x * 14.0 + Vector3.UP * 0.3, 0.0)
		await _frames(60)
		var hs: Vector3 = v.get_meta("half_size")
		var b := v.global_basis
		var c := v.global_position + Vector3.UP * hs.y * 0.9
		_look(c - b.z * (hs.z + 2.6) - b.x * (hs.x + 2.6) + Vector3.UP * 1.0, c)
		await _frames(6)
		await _shot("01_%s" % v.model_id)
		_look(c + b.z * (hs.z + 1.4) - b.x * 0.9 + Vector3.UP * -0.1, c + b.z * hs.z - Vector3.UP * 0.4)
		await _frames(6)
		await _shot("02_%s_badge" % v.model_id)
	cam.current = false
	# the aluguer by the start: enter sequence through the player's camera
	var car := _nearest("nakato_aluguer")
	player.teleport(car.door_spot().origin - car.global_basis.x * 3.0 + Vector3.UP * 0.3, 0.0)
	await _frames(40)
	player.camera_rig.snap_behind(car.global_rotation.y - PI * 0.5)
	player.camera_rig.rotate_by(Vector2(0.9, 0.05))
	await _frames(20)
	player.use_input = true
	await _frames(2)
	player.use_input = false
	var shots := {25: "03a_walk_up", 55: "03b_open_door", 95: "03c_get_in", 130: "03d_shut_door", 200: "03e_seated"}
	for f in 210:
		await physics_frame
		if shots.has(f):
			await _shot(shots[f])
	# a look through the window at the driver
	cam.current = true
	var s := car.seat().global_position
	_look(s - car.global_basis.x * 2.2 + car.global_basis.z * 0.6 + Vector3.UP * 0.3, s + Vector3.UP * 0.3)
	await _frames(4)
	await _shot("03f_driver_in_seat")
	cam.current = false
	player.move_input = Vector2(0, 1)
	await _frames(150)
	await _shot("04_driving_chase_cam")
	player.move_input = Vector2(0.8, 1)
	await _frames(40)
	await _shot("04b_turning")
	# bail out
	player.move_input = Vector2(0, 1)
	await _frames(60)
	player.use_input = true
	await _frames(2)
	player.use_input = false
	await _frames(14)
	await _shot("05a_bail")
	await _frames(20)
	await _shot("05b_tumble")
	await _frames(120)
	player.stats.set_health(100)
	# bike and quad
	for id in ["ventania_450", "brutus_monstro"]:
		var v := _nearest(id)
		player.teleport(v.door_spot().origin + Vector3.UP * 0.3, 0.0)
		await _frames(20)
		player.use_input = true
		await _frames(2)
		player.use_input = false
		await _frames(30)
		await _shot("06_%s_mount" % id)
		await _frames(90)
		player.move_input = Vector2(0, 1)
		await _frames(70)
		player.move_input = Vector2(0.9, 1)
		await _frames(30)
		await _shot("06_%s_riding" % id)
		player.move_input = Vector2.ZERO
		player.jump_input = true
		await _frames(120)
		player.jump_input = false
		player.use_input = true
		await _frames(2)
		player.use_input = false
		await _frames(120)
	# sunk in the sea
	var hilo := _nearest("nakato_hilo")
	player.teleport(hilo.door_spot().origin + Vector3.UP * 0.3, 0.0)
	await _frames(10)
	player.use_input = true
	await _frames(2)
	player.use_input = false
	await _frames(200)
	var sea := _deep_water(5.0)
	hilo.global_transform = Transform3D(Basis(), sea + Vector3.UP * 0.5)
	hilo.linear_velocity = Vector3.ZERO
	hilo.reset_physics_interpolation()
	await _frames(360)
	await _shot("07_sunk_o2")
	player.use_input = true
	await _frames(2)
	player.use_input = false
	await _frames(120)
	# museum model pins
	var mus := map.island("museum")
	player.teleport(Vector3((mus.center as Vector2).x, float(mus.plateau) + 0.5, (mus.center as Vector2).y), 0.0)
	await _frames(30)
	cam.current = true
	var model := main.find_child("Museum*", true, false) as Node3D
	var mc := Vector3((mus.center as Vector2).x, float(mus.plateau), (mus.center as Vector2).y)
	var h := map.island_flat_half(mus)
	var g := mc + Vector3(0, 0, -h.y + 14.0)
	_look(g + Vector3(4.0, 5.5, 6.5), g + Vector3(0, 0.8, 0))
	await _frames(10)
	await _shot("08_museum_pins")
	_look(g + Vector3(12.0, 2.5, -2.0), g + Vector3(9.0, 1.2, -5.0))
	await _frames(6)
	await _shot("08b_museum_legend")
	print("done (model node: %s)" % model)
	quit()


func _nearest(id: String) -> Vehicle:
	var best: Vehicle = null
	for v: Vehicle in main.get("vehicles").get_children():
		if v.model_id == id and (best == null or v.global_position.distance_to(player.global_position) < best.global_position.distance_to(player.global_position)):
			best = v
	return best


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
