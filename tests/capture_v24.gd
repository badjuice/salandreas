extends SceneTree
## Screenshots for the badlands, tree pits and supercar update:
##   godot --display-driver x11 --resolution 1600x900 --script res://tests/capture_v24.gd -- <outdir>
## badlands_low / badlands_high: open stony plain far from town; pit_*: tree pits on a sidewalk
## (with a palm, with flowers, round and square); ferrarghini_*: the supercar front, back, doors up.

var out_dir := "user://captures"


func _initialize() -> void:
	TrafficManager.in_scripts = true
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run.call_deferred()


func _run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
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
	var shots := []
	# badlands: land far from houses and roads, gently sloping
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var bad := Vector2.INF
	for k in 6000:
		var p := map.origin + Vector2(rng.randf() * map.size.x, rng.randf() * map.size.y)
		if map.height_at(p.x, p.y) < map.sea_level + 8.0 or not map.contains(p, 200.0):
			continue
		if map.on_airport(p, 100.0) or not map.buildings_near(p, 250.0).is_empty() or map.road_clearance(p, true) < 40.0:
			continue
		if map.normal_at(p.x, p.y).y < 0.97:
			continue
		bad = p
		break
	if bad != Vector2.INF and OS.get_environment("CAP_BAD") != "":
		shots.append(["badlands_low", bad, Vector3(-14, 2.2, 14), Vector3(0, 1.0, 0)])
		shots.append(["badlands_high", bad, Vector3(-90, 55, 90), Vector3.ZERO])
	# tree pits: the baked pit chunks (Pit_<square>_<tree>_<variant>_...): first instance of each
	var want := {"pit_tree_round": "Pit_0_1_", "pit_tree_square": "Pit_1_1_", "pit_flowers_round": "Pit_0_0_",
		"pit_flowers_square": "Pit_1_0_"}
	var pits := main.find_child("TreePits", true, false)
	if pits:
		for key: String in want:
			for c in pits.get_children():
				if not String(c.name).begins_with(want[key]):
					continue
				var mmi := c as MultiMeshInstance3D
				var at := mmi.global_transform * mmi.multimesh.get_instance_transform(0).origin
				shots.append([key, Vector2(at.x, at.z), Vector3(-1.8, 1.7, 1.8), Vector3(0, 0.1, 0)])
				if key.begins_with("pit_tree"):
					shots.append([key + "_street", Vector2(at.x, at.z), Vector3(-8, 5, 8), Vector3(0, 1.5, 0)])
				break
	for s in shots:
		var at: Vector2 = s[1]
		player.teleport(g.call(at, 1.0) + Vector3(8, 0, 8), 0.0)
		await _frames(90)
		cam.global_position = g.call(at, 0.0) + (s[2] as Vector3)
		cam.look_at(g.call(at, 0.0) + (s[3] as Vector3))
		cam.make_current()
		await _frames(30)
		await _shot(s[0])
	# the supercar on a main road
	var spot := Vector2.INF
	var yaw := 0.0
	for rd in map.roads:
		if rd["class"] == "major" and rd.width > 7.0:
			var pts: PackedVector3Array = rd.points
			var i := pts.size() / 2
			if i + 1 < pts.size():
				spot = Vector2(pts[i].x, pts[i].z)
				var d := pts[i + 1] - pts[i]
				yaw = atan2(-d.x, -d.z)
				break
	if spot != Vector2.INF:
		player.teleport(g.call(spot, 1.0) + Vector3(12, 0, 12), 0.0)
		var v: Vehicle = (load(VehicleCatalog.scene_path("ferrarghini")) as PackedScene).instantiate()
		v.paint = Color(0.78, 0.04, 0.03)
		main.add_child(v)
		v.global_transform = Transform3D(Basis(Vector3.UP, yaw), g.call(spot, 0.4))
		v.reset_physics_interpolation()
		await _frames(120)
		var b := v.global_basis
		var c := v.global_position
		for view in [["ferrarghini_front", -b.z * 5.5 + b.x * 3.2 + Vector3.UP * 1.6],
				["ferrarghini_rear", b.z * 5.5 - b.x * 3.0 + Vector3.UP * 1.8],
				["ferrarghini_side", -b.x * 6.0 + Vector3.UP * 1.2]]:
			cam.global_position = c + view[1]
			cam.look_at(c + Vector3.UP * 0.5)
			cam.make_current()
			await _frames(20)
			await _shot(view[0])
		v.set_door(1.0)
		v.set_door(1.0, 1)
		cam.global_position = c - b.z * 4.0 - b.x * 4.5 + Vector3.UP * 1.8
		cam.look_at(c + Vector3.UP * 0.6)
		await _frames(20)
		await _shot("ferrarghini_doors")
	quit()


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var path := out_dir.path_join(name + ".png")
	root.get_texture().get_image().save_png(path)
	print("CAP ", path)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame
