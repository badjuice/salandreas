extends SceneTree
## v0.15.2 shots (needs a display): the 25 cm blockout walls close up, every calçada pattern,
## the red Dynamo, fish in the ocean, the museum's 3D map model.
##   godot --display-driver x11 --disable-vsync --resolution 1600x900 --script res://tests/capture_v15b.gd -- <out_dir>

var out_dir := "user://v15b"
var main: Node3D
var player: Player
var map: MapData
var cam: Camera3D


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run.call_deferred()


func _run() -> void:
	map = MapData.new()
	map.load_dir("res://data/espargos")
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	player = main.get_node("Player")
	player.use_device_input = false
	main.get_node("HUD/Help").visible = false
	cam = Camera3D.new()
	cam.fov = 55.0
	main.add_child(cam)
	await _frames(60)

	# 1. a wall close up, from the street (the player for scale)
	var done := 0
	for b in map.buildings:
		if done >= 1 or int(b.get("storeys", 1)) < 2:
			continue
		var poly: PackedVector2Array = b.footprint
		var a := poly[0]
		var c := poly[1]
		if a.distance_to(c) < 8.0:
			continue
		var mid := (a + c) * 0.5
		var n := (c - a).orthogonal().normalized()
		var ctr := Vector2.ZERO
		for p in poly:
			ctr += p
		ctr /= poly.size()
		if n.dot(mid - ctr) < 0.0:
			n = -n
		var g := map.height_at(mid.x + n.x * 3.0, mid.y + n.y * 3.0)
		if map.road_clearance(mid + n * 4.0, true) > 6.0:
			continue
		player.teleport(Vector3(mid.x + n.x * 1.5, g + 0.3, mid.y + n.y * 1.5), 0.0)
		await _frames(40)
		_look(Vector3(mid.x + n.x * 6.0, g + 2.0, mid.y + n.y * 6.0), Vector3(mid.x, g + 1.6, mid.y))
		await _frames(8)
		await _shot("01_wall_closeup")
		done += 1

	# 2. calçada patterns: one street of each
	var seen := {}
	var mats := {}
	for pat in ["diagonal", "xadrez", "flores", "malha"]:
		mats[pat] = load("res://assets/materials/sidewalk_%s.tres" % pat)
	for road in map.roads:
		if seen.size() >= 4:
			break
		if not road.sidewalk or road["class"] == "major" or float(road.get("building_density", 0.0)) < 18.0:
			continue
		var h := absi(String(road.get("name", str(road.points[0]))).hash())
		if h % 5 == 0:
			continue
		var pat: String = ["diagonal", "xadrez", "flores", "malha"][h % 4]
		if seen.has(pat):
			continue
		var pts: PackedVector3Array = road.points
		if pts.size() < 3:
			continue
		var a: Vector3 = pts[pts.size() / 2]
		var b2: Vector3 = pts[pts.size() / 2 + 1]
		var dir := (b2 - a).normalized()
		var side := dir.cross(Vector3.UP).normalized()
		var sw := a + side * (float(road.width) * 0.5 + float(road.sidewalk_width) * 0.5)
		player.teleport(sw + dir * 3.0 + Vector3.UP * 0.3, 0.0)
		await _frames(30)
		_look(sw - dir * 2.5 + Vector3.UP * 2.2, sw + dir * 3.0)
		await _frames(8)
		await _shot("02_calcada_%s" % pat)
		seen[pat] = true

	# 3. the red Dynamo
	for v in main.get("vehicles").get_children():
		if v is Vehicle and String(v.get("model_id")).contains("dynamo"):
			var p: Vector3 = v.global_position
			var f: Vector3 = -v.global_transform.basis.z
			var r: Vector3 = v.global_transform.basis.x
			player.teleport(p + r * 4.0 + Vector3.UP, 0.0)
			await _frames(30)
			_look(p + f * 7.0 + r * 4.0 + Vector3.UP * 2.5, p + Vector3.UP)
			await _frames(8)
			await _shot("03_dynamo_red")
			break

	# 4. fish in the ocean
	var fish: Node3D = null
	for n in main.find_children("Fish_*", "", true, false):
		fish = n
		break
	if fish:
		player.teleport(fish.global_position + Vector3(0, 0, 6), 0.0)
		player.set_physics_process(false)
		await _frames(30)
		_look(fish.global_position + Vector3(4, 0.5, 6), fish.global_position + Vector3(0, -0.5, 0))
		await _frames(20)
		await _shot("04_ocean_fish")
		_look(fish.global_position + Vector3(-3, 2.5, -7), fish.global_position + Vector3(0, -1.0, 0))
		await _frames(20)
		await _shot("05_ocean_fish_2")
		player.set_physics_process(true)

	# 5. the museum's 3D map model
	var mus := map.island("museum")
	if not mus.is_empty():
		var m: Vector2 = mus.center
		var mh := map.island_flat_half(mus)
		var y: float = mus.plateau
		player.teleport(Vector3(m.x + 2, y + 0.5, m.y + 4), 0.0)
		await _frames(40)
		_look(Vector3(m.x + 4, y + 9, m.y + 2), Vector3(m.x, y + 1, m.y - mh.y + 14))
		await _frames(10)
		await _shot("06_museum_map_model")
		_look(Vector3(m.x - 6, y + 6, m.y - mh.y - 4), Vector3(m.x, y + 1, m.y - mh.y + 16))
		await _frames(10)
		await _shot("07_museum_map_model_2")
	quit()


func _look(from: Vector3, at: Vector3) -> void:
	cam.current = true
	cam.look_at_from_position(from, at)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png(out_dir.path_join(name + ".png"))
	print("[shot] ", name)
