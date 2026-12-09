extends SceneTree
## The climbing poses from the front: hanging from a ledge, shimmying, and pulling up onto it.
## godot --display-driver x11 --resolution 1280x720 --script res://tests/capture_climb.gd -- <out dir>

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
	for n in ["Help", "Stats"]:
		var ui := main.get_node("HUD").find_child(n, true, false) as CanvasItem
		if ui:
			ui.visible = false
	var map := MapData.new()
	map.load_dir("res://data/espargos")
	var zoo := map.island("zoo")
	var zh := map.island_flat_half(zoo)
	var c := Vector2(zoo.center.x - zh.x + 8.0, zoo.center.y + zh.y - 6.0)
	var cam := Camera3D.new()
	cam.fov = 50.0
	main.add_child(cam)
	# on the step outside the south glass, facing it
	player.teleport(Vector3(c.x, float(zoo.plateau) + 0.6, c.y + 3.2), 0.0)
	for i in 40:
		await physics_frame
	var ledge := player.probe_ledge(Vector3(0, 0, -1), player.grab_min, player.hang_max + 0.5)
	print("ledge ", ledge.get("y"))
	player.call("_start_hang", ledge)
	for i in 40:
		await physics_frame
	var p := player.global_position
	# from inside the tank, looking out at the face (the glass between is see-through)
	cam.current = true
	cam.look_at_from_position(p + Vector3(0.6, 1.4, -2.6), p + Vector3(0, 1.9, 0))
	await _shot("climb_hang_front")
	cam.look_at_from_position(p + Vector3(2.6, 1.2, 1.2), p + Vector3(0, 1.8, 0))
	await _shot("climb_hang_side")
	cam.look_at_from_position(p + Vector3(0.4, 1.6, 2.8), p + Vector3(0, 1.9, 0))
	await _shot("climb_hang_back")
	player.move_input = Vector2(1, 0)
	for i in 14:
		await physics_frame
	await _shot("climb_shimmy")
	player.move_input = Vector2.ZERO
	for i in 40:
		await physics_frame
	player.jump_input = true
	for i in 12:
		await physics_frame
	player.jump_input = false
	cam.look_at_from_position(player.global_position + Vector3(2.4, 2.4, 2.4), player.global_position + Vector3(0, 2.0, -0.3))
	await _shot("climb_up_a")
	for i in 10:
		await physics_frame
	await _shot("climb_up_b")
	quit()


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png(out_dir.path_join(name + ".png"))
	print("[shot] ", name)
