extends SceneTree
## Screenshots after the mesh diet: a road bend, a junction, hills (terrain grids meeting), the
## shore (water cut under land), the museum model.
##   godot --display-driver x11 --resolution 1600x900 --script res://tests/capture_lean.gd -- <outdir>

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
	# a sharp bend on a town street (sidewalks), and a junction where three roads end together
	var bend := Vector2.INF
	var junction := Vector2.INF
	var ends := {}
	for rd in map.roads:
		var pts: PackedVector3Array = rd.points
		for q: Vector3 in [pts[0], pts[-1]]:
			var k := Vector2i(roundi(q.x / 2.0), roundi(q.z / 2.0))
			ends[k] = ends.get(k, 0) + 1
			if ends[k] == 3 and junction == Vector2.INF and Vector2(q.x, q.z).length() < 400.0:
				junction = Vector2(q.x, q.z)
		if bend == Vector2.INF and rd.sidewalk:
			for i in range(1, pts.size() - 1):
				var a := Vector2(pts[i].x - pts[i - 1].x, pts[i].z - pts[i - 1].z)
				var b := Vector2(pts[i + 1].x - pts[i].x, pts[i + 1].z - pts[i].z)
				if a.length() > 3.0 and b.length() > 3.0 and absf(a.angle_to(b)) > deg_to_rad(35.0):
					bend = Vector2(pts[i].x, pts[i].z)
					break
	var shots := []
	# road paint: a painted two-way main road, a painted one-way street, a zebra, a roundabout
	var want := {"paint_major": true, "paint_oneway": true, "zebra": true, "roundabout": true}
	for rd in map.roads:
		var pts: PackedVector3Array = rd.points
		var mid := Vector2(pts[pts.size() / 2].x, pts[pts.size() / 2].z)
		var long := 0.0
		for i in pts.size() - 1:
			long += pts[i].distance_to(pts[i + 1])
		if want.has("paint_major") and rd.markings and rd.oneway == 0 and rd["class"] == "major" and long > 80.0:
			shots.append(["paint_major", mid, Vector3(-10, 14, 10)])
			want.erase("paint_major")
		elif want.has("paint_oneway") and rd.markings and rd.oneway != 0 and not rd.roundabout and long > 70.0:
			shots.append(["paint_oneway", mid, Vector3(-10, 14, 10)])
			want.erase("paint_oneway")
		elif want.has("zebra") and not (rd.crossings as PackedVector2Array).is_empty():
			shots.append(["zebra", (rd.crossings as PackedVector2Array)[0], Vector3(-7, 10, 7)])
			want.erase("zebra")
		elif want.has("roundabout") and rd.roundabout:
			shots.append(["roundabout", mid, Vector3(-18, 30, 18)])
			want.erase("roundabout")
	if bend != Vector2.INF:
		shots.append(["road_bend", bend, Vector3(-14, 16, 14)])
	if junction != Vector2.INF:
		shots.append(["road_junction", junction, Vector3(-18, 20, 18)])
	# the highest ground: hills, where fine and coarse terrain grids meet
	var best := -INF
	var peak := Vector2.ZERO
	for r in range(0, map.rows, 8):
		for c in range(0, map.cols, 8):
			if map.h(c, r) > best:
				best = map.h(c, r)
				peak = map.origin + Vector2(c, r) * map.step
	shots.append(["hills", peak, Vector3(-160, 60, 160)])
	shots.append(["hills_low", peak + Vector2(-120, 120), Vector3(-25, 6, 25)])
	if not map.coast_loop.is_empty():
		var q: Dictionary = map.coast_loop[map.coast_loop.size() / 3]
		shots.append(["shore", q.pos - q.normal * 20.0, Vector3(q.normal.x * 60.0, 25, q.normal.y * 60.0)])
	var mus := map.island("museum")
	if not mus.is_empty():
		shots.append(["museum_model", mus.center, Vector3(-30, 25, 30)])
	for s in shots:
		var at: Vector2 = s[1]
		player.teleport(g.call(at, 1.0), 0.0)
		await _frames(90)
		cam.global_position = g.call(at, 0.0) + (s[2] as Vector3)
		cam.look_at(g.call(at, 0.0))
		cam.make_current()
		await _frames(30)
		await _shot(s[0])
	quit()


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var path := out_dir.path_join(name + ".png")
	root.get_texture().get_image().save_png(path)
	print("CAP ", path)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame
