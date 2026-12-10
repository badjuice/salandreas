extends SceneTree
## Swimming from the side at water level: floating with the waves, the wake behind a swimmer,
## and breath bubbles under water.
## godot --display-driver x11 --resolution 1280x720 --script res://tests/capture_swim.gd -- <out dir>

var out_dir := "user://shots"


func _initialize() -> void:
	TrafficManager.in_scripts = true
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run.call_deferred()


func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	var player: Player = main.get_node("Player")
	player.use_device_input = false
	player.stats.god_mode = true
	var map := MapData.new()
	map.load_dir("res://data/espargos")
	var N: Vector2 = map.port.normal
	var T: Vector2 = map.port.tangent
	var mid_u: float = (PortBuilder.JETTIES[0] + PortBuilder.JETTIES[1]) * 0.5
	var p: Vector2 = map.port.quay_mid + T * mid_u + N * 25.0
	player.teleport(Vector3(p.x, 0.3, p.y), atan2(-T.x, -T.y))
	for i in 90:
		await physics_frame
	var cam := Camera3D.new()
	cam.fov = 45.0
	main.add_child(cam)
	cam.current = true
	var side := Vector3(N.x, 0, N.y)
	# floating still: three moments through the swell
	for k in 3:
		var q := player.global_position
		cam.look_at_from_position(Vector3(q.x, 0.35, q.z) + side * 4.5, Vector3(q.x, 0.1, q.z))
		await _shot("swim_float_%d" % k)
		for i in 37:
			await physics_frame
	# swimming along: the wake
	player.move_input = Vector2(0, 1)
	player.sprint_input = true
	for i in 150:
		await physics_frame
	var q := player.global_position
	var fwd := -player.model.global_basis.z
	cam.look_at_from_position(q - fwd * 4.0 + side * 3.0 + Vector3.UP * 2.6, q - fwd * 1.5)
	await _shot("swim_wake")
	cam.look_at_from_position(Vector3(q.x, 0.4, q.z) + side * 5.0 + fwd * 1.0, Vector3(q.x, 0.0, q.z) - fwd * 1.0)
	await _shot("swim_wake_side")
	player.move_input = Vector2.ZERO
	player.sprint_input = false
	# under water: breath bubbles
	player.crouch_input = true
	for i in 50:
		await physics_frame
	player.crouch_input = false
	for i in 80:
		await physics_frame
	q = player.global_position
	cam.look_at_from_position(q + side * 3.5 + Vector3.UP * 0.6, q + Vector3.UP * 1.2)
	await _shot("dive_bubbles")
	for i in 40:
		await physics_frame
	await _shot("dive_bubbles_b")
	quit()


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png(out_dir.path_join(name + ".png"))
	print("[shot] ", name)
