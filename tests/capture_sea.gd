extends SceneTree
## Screenshots of the water (depth colour from the sea's height texture), near the beach.
##   godot --display-driver x11 --resolution 1600x900 --script res://tests/capture_sea.gd -- <outdir>

var out_dir := "user://captures"


func _initialize() -> void:
	TrafficManager.in_scripts = true
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run.call_deferred()


func _run() -> void:
	var main: Node3D = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	(main.get_node("Player") as Player).use_device_input = false
	var map := MapData.shared()
	var cam := Camera3D.new()
	cam.fov = 60.0
	cam.far = 4000.0
	main.add_child(cam)
	await _frames(60)
	# walk in from the west edge of the map along a few rows until the ground rises out of the sea
	var n := 0
	for row in [0.3, 0.5, 0.7]:
		var z: float = map.origin.y + map.size.y * row
		var x: float = map.origin.x + 5.0
		while x < map.origin.x + map.size.x and map.height_at(x, z) < map.sea_level + 0.5:
			x += 4.0
		var shore := Vector3(x, map.sea_level, z)
		cam.global_position = shore + Vector3(25, 18, 0)
		cam.look_at(shore + Vector3(-90, 0, 0))
		cam.make_current()
		await _frames(40)
		get_root().get_viewport().get_texture().get_image().save_png(out_dir.path_join("sea_%d.png" % n))
		n += 1
	quit()


func _frames(k: int) -> void:
	for i in k:
		await process_frame
