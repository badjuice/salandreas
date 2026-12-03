extends SceneTree
## Screenshots of the landmarks (needs a display):
##   godot --display-driver x11 --script res://tests/capture_landmarks.gd -- <out_dir>

var out_dir := "user://captures_landmarks"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run.call_deferred()


func _run() -> void:
	var map := MapData.new()
	map.load_dir("res://data/espargos")
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	var player: Player = main.get_node("Player")
	player.use_device_input = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await _frames(30)
	var cam := Camera3D.new()
	cam.cull_mask = 0xFFFFF & ~(1 << 19)
	cam.far = 3000
	main.add_child(cam)

	# the player in front of each featured building: game camera, minimap blips, location text
	for b in map.buildings:
		if b.feature == "" or not b.has("front"):
			continue
		var f: Dictionary = b.front
		var p: Vector2 = f.pos + f.normal * 16.0
		player.teleport(Vector3(p.x, map.height_at(p.x, p.y) + 0.5, p.y), atan2(f.normal.x, f.normal.y))
		await _frames(15)
		await _shot("game_" + b.feature)
		cam.current = true
		var e: Vector2 = f.pos + f.normal * 22.0 + Vector2(f.normal.y, -f.normal.x) * 10.0
		cam.global_position = Vector3(e.x, map.height_at(e.x, e.y) + 7.0, e.y)
		cam.look_at(Vector3(f.pos.x, map.height_at(f.pos.x, f.pos.y) + 3.5, f.pos.y))
		await _frames(3)
		await _shot("view_" + b.feature)
		cam.current = false
	# stadium and pitches from above, monuments, the mast, a shop sign street
	for a in map.areas:
		if a.kind == "stadium":
			var c := Vector2.ZERO
			for q in a.polygon:
				c += q
			c /= a.polygon.size()
			await _look(cam, map, c + Vector2(90, 90), c, 60.0, "stadium")
	for pt in map.points:
		await _look(cam, map, pt.pos + Vector2(9, 9), pt.pos, 3.5, "monument_" + pt.kind)
	for b in map.buildings:
		if b.kind == "tower":
			await _look(cam, map, b.center + Vector2(70, 60), b.center + Vector2(0, 0), 25.0, "mast")
		if b.kind == "church" and b.has("front"):
			await _look(cam, map, b.front.pos + b.front.normal * 25.0, b.front.pos, 6.0, "church_%d" % b.id)
	var i := 0
	for b in map.buildings:
		if b.kind == "shop" and b.has("front") and i < 2:
			i += 1
			await _look(cam, map, b.front.pos + b.front.normal * 9.0 + Vector2(b.front.normal.y, -b.front.normal.x) * 4.0,
				b.front.pos, 2.0, "shop_%d" % i, 2.6)
	quit(0)


func _look(cam: Camera3D, map: MapData, from: Vector2, to: Vector2, height: float, name: String, target_h := 1.0) -> void:
	cam.current = true
	cam.global_position = Vector3(from.x, map.height_at(from.x, from.y) + height, from.y)
	cam.look_at(Vector3(to.x, map.height_at(to.x, to.y) + target_h, to.y))
	await _frames(3)
	await _shot(name)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png(out_dir.path_join(name + ".png"))
	print("saved ", name)
