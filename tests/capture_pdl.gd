extends SceneTree
## Screenshots for v0.24: Pedra de Lume and Palmeira (the towns, their harbours, the coast
## bending round them), the roads to them from town over the made-up desert (OSM gap roads),
## the last piece south of the runway, and the big map zoomed out.
##   godot --display-driver x11 --resolution 1600x900 --script res://tests/capture_pdl.gd -- <outdir>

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
	var player: Player = main.get_node("Player")
	player.use_device_input = false
	var map := MapData.new()
	map.load_dir("res://data/espargos")
	var cam := Camera3D.new()
	cam.fov = 60.0
	cam.far = 4000.0
	main.add_child(cam)
	for n in ["Help", "Stats"]:
		var ui := main.get_node("HUD").find_child(n, true, false) as CanvasItem
		if ui:
			ui.visible = false
	await _frames(60)
	# [name, export whose frame centre is the target (or a point), camera offset]
	var shots := [
		["pdl_high", "990593", Vector3(-420, 260, 380)],
		["pdl_low", "990593", Vector3(-120, 30, 140)],
		["pdl_from_sea", "990593", Vector3(380, 60, 120)],
		["road_to_pdl", Vector3(3217.5, 17.0, -1491.2), Vector3(-60, 14, 40)],
		["road_to_pdl_high", Vector3(3217.5, 17.0, -1491.2), Vector3(-500, 300, 450)],
		["palmeira_high", "5C3903", Vector3(420, 260, 380)],
		["palmeira_low", "5C3903", Vector3(120, 30, 140)],
		["palmeira_from_sea", "5C3903", Vector3(-420, 60, 60)],
		["road_to_palmeira", Vector3(-2950.5, 21.5, -1848.4), Vector3(60, 14, 40)],
		["runway_last_south", "9726F8", Vector3(-330, 200, 300)],
	]
	for s in shots:
		var t: Vector3
		if s[1] is String:
			var c := map.export_frame(s[1]).get_center()
			t = Vector3(c.x, 0, c.y)
		else:
			t = s[1]
		t.y = map.height_at(t.x, t.z)
		player.teleport(t + Vector3.UP * 1.0, 0.0)
		await _frames(90)
		cam.global_position = t + (s[2] as Vector3)
		cam.look_at(t + Vector3.UP * 5.0)
		cam.make_current()
		await _frames(30)
		await _shot(s[0])
	print("CAP zone at the village: ", main.get_node("LocationHud").get("_zone") if main.has_node("LocationHud") else "?")
	await _frames(30)
	var big: BigMap = main.get_node("BigMap")
	big.show_map()
	await _frames(10)
	for i in 40:
		big._zoom_at(root.get_visible_rect().size * 0.5, 1.15)
	await _frames(10)
	await _shot("map_zoomed_out")
	big.close()
	quit()


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var path := "%s/%s.png" % [out_dir, name]
	root.get_texture().get_image().save_png(path)
	print("CAP ", path)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame
