extends SceneTree
## Screenshots of the photo-textured ground: the runway, a taxiway, the apron (close and from
## above), and the bare stony plains (OSM bare rock), close and from higher up.
##   godot --display-driver x11 --resolution 1600x900 --script res://tests/capture_ground.gd -- <outdir>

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
	var map := MapData.shared()
	var cam := Camera3D.new()
	cam.fov = 60.0
	cam.far = 4000.0
	main.add_child(cam)
	for n in ["Help", "Stats"]:
		var ui := main.get_node("HUD").find_child(n, true, false) as CanvasItem
		if ui:
			ui.visible = false
	await _frames(60)
	var g := func(p: Vector2, up: float) -> Vector3: return Vector3(p.x, map.height_at(p.x, p.y) + up, p.y)
	var look := func(name: String, from: Vector3, at: Vector3) -> void:
		player.teleport(at + Vector3.UP, 0.0)
		await _frames(50)
		cam.global_position = from
		cam.look_at(at)
		cam.make_current()
		await _frames(15)
		await _shot(name)
	# runway: mid-length, standing at the edge and from a little higher
	var r: Dictionary = map.airport.runways[0]
	var line: PackedVector2Array = r.line
	var mid: Vector2 = line[0].lerp(line[-1], 0.35)
	var along: Vector2 = (line[-1] - line[0]).normalized()
	var side := Vector2(-along.y, along.x)
	await look.call("runway_close", g.call(mid + side * 14.0, 2.0), g.call(mid + along * 25.0, 0.0))
	await look.call("runway_high", g.call(mid + side * 60.0 - along * 40.0, 30.0), g.call(mid + along * 60.0, 0.0))
	# a taxiway
	var tw: Dictionary = map.airport.taxiways[0]
	var tl: PackedVector2Array = tw.line
	var tm: Vector2 = tl[tl.size() / 2]
	var td: Vector2 = (tl[tl.size() / 2 + 1] - tm).normalized() if tl.size() > tl.size() / 2 + 1 else (tm - tl[0]).normalized()
	await look.call("taxiway", g.call(tm - td * 12.0 + Vector2(-td.y, td.x) * 6.0, 2.5), g.call(tm + td * 15.0, 0.0))
	# the apron
	var a: PackedVector2Array = map.airport.aprons[0]
	var c := Vector2.ZERO
	for q in a:
		c += q
	c /= a.size()
	await look.call("apron_close", g.call(c + Vector2(8, 8), 2.0), g.call(c - Vector2(10, 10), 0.0))
	await look.call("apron_high", g.call(c + Vector2(-90, 90), 50.0), g.call(c, 0.0))
	# bare rock: the first big patch of it in the land cover, scanning the map in a coarse grid
	var img := (load(map.landcover_a_path) as Texture2D).get_image()
	if img.is_compressed():
		img.decompress()
	var spots: Array[Vector2] = []
	for j in range(40, img.get_height() - 40, 60):
		for i in range(40, img.get_width() - 40, 60):
			var ok := true
			for k in [Vector2i(0, 0), Vector2i(20, 0), Vector2i(-20, 0), Vector2i(0, 20), Vector2i(0, -20)]:
				if img.get_pixel(i + k.x, j + k.y).b < 0.6:
					ok = false
			if ok:
				spots.append(map.origin + Vector2(i, j) * map.step)
	print("CAP bare rock spots: ", spots.size())
	for s in [0, spots.size() / 2]:
		if s >= spots.size():
			break
		var p: Vector2 = spots[s]
		await look.call("rock_close_%d" % s, g.call(p + Vector2(4, 4), 1.7), g.call(p - Vector2(8, 8), 0.0))
		await look.call("rock_mid_%d" % s, g.call(p + Vector2(30, 30), 12.0), g.call(p - Vector2(40, 40), 0.0))
		await look.call("rock_high_%d" % s, g.call(p + Vector2(120, 120), 70.0), g.call(p - Vector2(80, 80), 0.0))
	quit()


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var path := "%s/%s.png" % [out_dir, name]
	root.get_texture().get_image().save_png(path)
	print("CAP ", path)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame
