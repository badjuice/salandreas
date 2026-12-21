extends SceneTree
## Screenshots for v0.24: the two exports south and west of the airport (the runway's south end),
## the runway ends, the apron, a windsock, and the big map (zoomed out, layers off, frame time while dragging).
##   godot --display-driver x11 --resolution 1600x900 --script res://tests/capture_south.gd -- <outdir>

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
	# [name, export whose frame centre is the target, camera offset]
	var shots := [
		["runway_south", "DEC86E", Vector3(-330, 200, 300)],
		["runway_south_low", "DEC86E", Vector3(-160, 45, 160)],
		["airport_west", "F3B9D0", Vector3(-330, 200, 300)],
		["airport_west_low", "F3B9D0", Vector3(160, 45, -160)],
	]
	for s in shots:
		var fr: Rect2 = map.export_frame(s[1])
		var c := fr.get_center()
		var t := Vector3(c.x, 0, c.y)
		t.y = map.height_at(t.x, t.z)
		player.teleport(t + Vector3.UP * 1.0, 0.0)
		await _frames(90)
		cam.global_position = t + (s[2] as Vector3)
		cam.look_at(t + Vector3.UP * 5.0)
		cam.make_current()
		await _frames(30)
		await _shot(s[0])
	# the airport up close: down the runway from behind a threshold, the numbers from above, the
	# apron, a windsock
	if not map.airport.is_empty():
		var r: Dictionary = map.airport.runways[0]
		var line: PackedVector2Array = r.line
		for end in 2:
			var p0: Vector2 = line[0] if end == 0 else line[-1]
			var into: Vector2 = ((line[1] - line[0]) if end == 0 else (line[-2] - line[-1])).normalized()
			var g := func(p: Vector2, up: float) -> Vector3: return Vector3(p.x, map.height_at(p.x, p.y) + up, p.y)
			player.teleport(g.call(p0 - into * 30.0, 1.0), 0.0)
			await _frames(60)
			cam.global_position = g.call(p0 - into * 70.0, 18.0)
			cam.look_at(g.call(p0 + into * 260.0, 0.0))
			cam.make_current()
			await _frames(20)
			await _shot("runway_end_%d" % end)
			cam.global_position = g.call(p0 + into * 20.0, 70.0)
			cam.look_at(g.call(p0 + into * 55.0, 0.0))
			await _frames(5)
			await _shot("runway_numbers_%d" % end)
			if end == 0:
				var left := Vector2(-into.y, into.x)
				var ws: Vector2 = p0 + into * 300.0 - left * (float(r.width) * 0.5 + 60.0)
				cam.global_position = g.call(ws + into * 9.0 + left * 6.0, 4.0)
				cam.look_at(g.call(ws, 5.0))
				await _frames(5)
				await _shot("windsock")
		if not (map.airport.aprons as Array).is_empty():
			var a: PackedVector2Array = map.airport.aprons[0]
			var c := Vector2.ZERO
			for q in a:
				c += q
			c /= a.size()
			var cy := map.height_at(c.x, c.y)
			player.teleport(Vector3(c.x, cy + 1.0, c.y), 0.0)
			await _frames(60)
			cam.global_position = Vector3(c.x - 120.0, cy + 70.0, c.y + 120.0)
			cam.look_at(Vector3(c.x, cy, c.y))
			await _frames(20)
			await _shot("apron")
	# the big map: zoomed out to the whole island, then the layers off one by one, then a drag
	player.teleport(Vector3(0, map.height_at(0, 0) + 1.0, 0), 0.0)
	await _frames(30)
	var big: BigMap = main.get_node("BigMap")
	big.show_map()
	await _frames(10)
	await _shot("map_default")
	for i in 40:
		big._zoom_at(root.get_visible_rect().size * 0.5, 1.15)
	await _frames(10)
	await _shot("map_zoomed_out")
	big._size = 900.0
	big._update_camera()
	await _frames(10)
	await _shot("map_900m")
	for id in ["names", "borders", "vehicles"]:
		big._set_shown(id, false)
	await _frames(5)
	await _shot("map_layers_off")
	for id in BigMap.shown:
		big._set_shown(id, true)
	var ti := Time.get_ticks_usec()
	await _frames(60)
	print("CAP map idle: %.2f ms per frame over 60 frames" % [(Time.get_ticks_usec() - ti) / 1000.0 / 60.0])
	# a drag: frame time while panning, every frame a 12 px move
	var t0 := Time.get_ticks_usec()
	var n := 0
	for i in 120:
		var ev := InputEventMouseMotion.new()
		ev.relative = Vector2(12, 5) * (1.0 if i < 60 else -1.0)
		big._dragging = true
		big._on_gui_input(ev)
		await process_frame
		n += 1
	print("CAP map drag: %.2f ms per frame over %d frames" % [(Time.get_ticks_usec() - t0) / 1000.0 / n, n])
	big._dragging = false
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
