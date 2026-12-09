extends SceneTree
## Looks at where two topographic exports meet (roads carried across, ground eased).
## godot --display-driver x11 --resolution 1280x720 --script res://tests/capture_seam.gd -- <out dir>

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
	var cam := Camera3D.new()
	cam.fov = 60.0
	main.add_child(cam)
	var spots := {"seam_band_east": Vector2(713, -492), "seam_band_mid": Vector2(890, -492), "seam_band_west": Vector2(240, -500)}
	for name: String in spots:
		var p: Vector2 = spots[name]
		var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, 300, p.y), Vector3(p.x, -50, p.y), 1)
		player.teleport(Vector3(p.x, 60, p.y + 30), 0.0)
		for i in 60:
			await physics_frame
		var hit := player.get_world_3d().direct_space_state.intersect_ray(q)
		var g: Vector3 = hit.position if hit else Vector3(p.x, 10, p.y)
		cam.current = true
		cam.look_at_from_position(g + Vector3(0, 55, 55), g)
		for i in 30:
			await physics_frame
		await RenderingServer.frame_post_draw
		root.get_viewport().get_texture().get_image().save_png(out_dir.path_join(name + ".png"))
		print("[shot] ", name)
	quit()
