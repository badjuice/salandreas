extends SceneTree
## Screenshots for v0.25 (the whole island): the Pedra de Lume crater from its rim (dry floor,
## no sea in it), the seam between the 2 m core and the 8 m island, Santa Maria and the south,
## Monte Grande and the north coast, each islet with its bridge, and the big map zoomed out.
## Godot's memory use is written to <outdir>/memory.txt.
##   godot --display-driver x11 --resolution 1600x900 --script res://tests/capture_island.gd -- <outdir>

var out_dir := "user://captures"
var _mem: FileAccess


func _initialize() -> void:
	TrafficManager.in_scripts = true
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	_mem = FileAccess.open(out_dir.path_join("memory.txt"), FileAccess.WRITE)
	_run.call_deferred()


func _log_mem(tag: String) -> void:
	_mem.store_line("%s static %.0f MB, video %.0f MB, objects %d, nodes %d" % [tag,
		Performance.get_monitor(Performance.MEMORY_STATIC) / 1e6,
		Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1e6,
		Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.OBJECT_NODE_COUNT)])
	_mem.flush()


func _run() -> void:
	_log_mem("start")
	var main: Node3D = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_log_mem("loaded")
	var player: Player = main.get_node("Player")
	player.use_device_input = false
	main.set_view_distance(2600.0)
	var map := MapData.shared()
	var cam := Camera3D.new()
	cam.fov = 60.0
	cam.far = 6000.0
	cam.cull_mask &= ~MinimapGeometry.LAYER   # the minimap's world floats at y = 400 m
	main.add_child(cam)
	for n in ["Help", "Stats"]:
		var ui := main.get_node("HUD").find_child(n, true, false) as CanvasItem
		if ui:
			ui.visible = false
	await _frames(60)
	# the island's highest point (Monte Grande)
	var g := map.base
	var best := -INF
	var top := Vector2.ZERO
	for r in range(0, g.rows, 4):
		for c in range(0, g.cols, 4):
			var h := g.heights[r * g.cols + c]
			if h > best:
				best = h
				top = g.origin + Vector2(c, r) * g.step
	var crater := map.export_frame("DFC186").get_center() + Vector2(0, -60)
	var santa := _place(map, "Santa Maria", Vector2(2500, 16000))
	var murdeira := _place(map, "Murdeira", Vector2(-3500, 8000))
	var shots := [
		["crater_rim", crater, Vector3(-260, 70, 300)],
		["crater_high", crater, Vector3(-700, 520, 650)],
		["core_seam_south", Vector2(map.core_rect.get_center().x, map.core_rect.end.y), Vector3(-300, 160, 420)],
		["core_seam_west", Vector2(map.core_rect.position.x, map.core_rect.get_center().y), Vector3(-450, 180, 250)],
		["santa_maria", santa, Vector3(-900, 600, -900)],
		["murdeira", murdeira, Vector3(-700, 350, -700)],
		["monte_grande", top, Vector3(-900, 300, 900)],
		["north_coast", top + Vector2(0, -2500), Vector3(-600, 400, 900)],
	]
	for isl in map.islands:
		if isl.kind in ["gym", "zoo", "museum", "range"]:
			shots.append(["islet_" + isl.kind, isl.center, Vector3(-220, 120, 260)])
	for s in shots:
		var t2: Vector2 = s[1]
		var t := Vector3(t2.x, map.height_at(t2.x, t2.y), t2.y)
		player.teleport(t + Vector3.UP * 1.0, 0.0)
		await _frames(120)
		cam.global_position = t + (s[2] as Vector3)
		cam.look_at(t + Vector3.UP * 5.0)
		cam.make_current()
		await _frames(30)
		await _shot(s[0])
		_log_mem(s[0])
	var info := main.find_child("LocationInfo", true, false)
	if info:
		print("CAP zones: crater ", info.zone_at(crater), ", santa maria ", info.zone_at(santa), ", top ", info.zone_at(top))
	await _frames(30)
	var big: BigMap = main.get_node("BigMap")
	big.show_map()
	await _frames(10)
	for i in 40:
		big._zoom_at(root.get_visible_rect().size * 0.5, 1.15)
	await _frames(10)
	await _shot("map_zoomed_out")
	big.close()
	_log_mem("end")
	quit()


func _place(map: MapData, name: String, fallback: Vector2) -> Vector2:
	for pl in map.island_places:
		if pl.name == name:
			return pl.pos
	return fallback


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var path := "%s/%s.png" % [out_dir, name]
	root.get_texture().get_image().save_png(path)
	print("CAP ", path)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame
