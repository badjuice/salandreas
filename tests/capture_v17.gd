extends SceneTree
## Screenshots for v0.17 (police and the wanted level): cops on the chase, aiming and firing,
## the stars and the cop dots on the radar, BUSTED.
##   godot --display-driver x11 --resolution 1600x900 --script res://tests/capture_v17.gd -- <outdir>

var main: Node3D
var player: Player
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
	await _frames(120)
	var st := player.stats
	st.god_mode = true
	var wanted: Wanted = main.get_node("Wanted")
	st.set_wanted(1)
	var t := 0
	while wanted.cops.size() < 2 and t < 900:
		await _frames(10)
		t += 10
	# bring them in front, running at the player
	var fwd := -player.camera_rig.camera.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var k := 0
	for cop in wanted.cops:
		cop.global_position = player.global_position + fwd * (14.0 + k * 3.0) + fwd.cross(Vector3.UP) * (k * 2.5 - 1.2)
		cop.reset_physics_interpolation()
		k += 1
	await _frames(40)
	await _shot("v17_chase")
	st.set_wanted(3)
	await _frames(60)
	for cop in wanted.cops:
		if cop.global_position.distance_to(player.global_position) > 16.0:
			cop.global_position = player.global_position + fwd * 12.0
			cop.reset_physics_interpolation()
	await _frames(int(3.5 * 60.0))
	await _shot("v17_shooting")
	# close-up on one cop
	var cop: Police = wanted.cops[0]
	var away := (player.global_position - cop.global_position)
	away.y = 0.0
	away = away.normalized()
	var spot := cop.global_position + away * 4.5
	player.teleport(spot, atan2(away.x, away.z))
	await _frames(40)
	await _shot("v17_cop")
	st.set_wanted(1)
	cop.global_position = player.global_position + fwd * 3.0
	cop.reset_physics_interpolation()
	t = 0
	while not (main.get("wasted") as WastedScreen).visible and t < 600:
		await _frames(10)
		t += 10
	await _frames(int(2.5 * 60.0))
	await _shot("v17_busted")
	await _frames(int(5.0 * 60.0))
	await _shot("v17_released")
	quit()


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png(out_dir.path_join(name + ".png"))
	print("[shot] ", name)
