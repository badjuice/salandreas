extends SceneTree
## Screenshot tour of the map and its points of interest (needs a display):
##   godot --display-driver x11 --script res://tests/capture_tour.gd -- <out_dir>
## For each target the camera circles around until it has a clear view (not inside a
## building, nothing solid between it and the target).

var out_dir := "user://tour"
var map := MapData.new()
var main: Node3D
var cam: Camera3D


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run.call_deferred()


func _run() -> void:
	map.load_dir("res://data/espargos")
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	var player: Player = main.get_node("Player")
	player.use_device_input = false
	main.get_node("HUD").visible = false
	cam = Camera3D.new()
	cam.cull_mask = 0xFFFFF & ~(1 << 19)
	cam.far = 4000
	main.add_child(cam)
	cam.current = true
	await _frames(20)

	var env: Environment = main.get_node("WorldEnvironment").environment
	var fog := env.fog_enabled
	env.fog_enabled = false
	# whole map: straight down (orthographic), then a high oblique view
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = maxf(map.size.x, map.size.y)
	cam.global_transform = Transform3D(Basis.from_euler(Vector3(-PI / 2, 0, 0)), Vector3(0, 600, 0))
	await _shot("00_map_topdown")
	cam.projection = Camera3D.PROJECTION_PERSPECTIVE
	cam.fov = 60
	cam.global_position = Vector3(380, 260, 420)
	cam.look_at(Vector3(-40, 20, -20))
	await _shot("01_overview_from_southeast")
	cam.global_position = Vector3(-420, 160, -60)
	cam.look_at(Vector3(60, 15, 40))
	await _shot("02_overview_from_monte_curral")
	env.fog_enabled = fog

	var n := 3
	for b in map.buildings:
		if b.feature != "" and b.has("front"):
			await _view(b.front.pos, b.front.normal, 24.0, 6.0, 3.0, "%02d_%s" % [n, b.feature])
			n += 1
	for a in map.areas:
		if a.kind == "stadium":
			var c := _centroid(a.polygon)
			await _view(c, Vector2(1, 1).normalized(), 110.0, 55.0, 0.0, "%02d_stadium" % n)
			n += 1
	var pitches := 0
	for a in map.areas:
		if a.kind == "pitch" and pitches < 2 and not Geometry2D.is_point_in_polygon(a.center, _stadium_poly()):
			pitches += 1
			await _view(a.center, Vector2.from_angle(a.angle + 0.6), a.size.x * 1.1, 30.0, 0.0, "%02d_pitch_%d" % [n, pitches])
			n += 1
	for a in map.areas:
		if a.kind == "pool":
			await _view(_centroid(a.polygon), Vector2(1, 0.4).normalized(), 18.0, 9.0, 0.0, "%02d_pools" % n)
			n += 1
			break
	var plazas := 0
	for a in map.areas:
		if a.kind == "plaza" and plazas < 1 and absf(_area(a.polygon)) > 400.0:
			plazas += 1
			await _view(_centroid(a.polygon), Vector2(0.3, 1).normalized(), 26.0, 8.0, 0.0, "%02d_plaza" % n)
			n += 1
	for pt in map.points:
		var q := LandmarkBuilder._free_spot(map, pt.pos, 2.5)
		await _view(q, Vector2(1, 0.8).normalized(), 11.0, 2.5, 3.0, "%02d_monument_%s" % [n, pt.kind])
		n += 1
	for b in map.buildings:
		if b.kind == "tower":
			await _view(b.center, Vector2(0.7, 1).normalized(), 75.0, 14.0, 20.0, "%02d_monte_curral_mast" % n)
			n += 1
	for b in map.buildings:
		if b.kind == "church" and b.has("front"):
			await _view(b.front.pos, b.front.normal, 26.0, 5.0, 5.0, "%02d_church_%d" % [n, b.id])
			n += 1
	var shops := 0
	for b in map.buildings:
		if b.kind in ["market", "shop", "civic"] and b.has("front") and not b.signs.is_empty() and shops < 3:
			shops += 1
			await _view(b.front.pos, b.front.normal, maxf(12.0, b.front.length * 0.7), 3.0, 2.6, "%02d_sign_%s" % [n, String(b.signs[0]).to_snake_case().left(20)])
			n += 1
	quit(0)


## Look at `target` from `dist` metres away along `dir` (rotated if blocked), `height` up.
func _view(target: Vector2, dir: Vector2, dist: float, height: float, target_h: float, name: String) -> void:
	var t3 := Vector3(target.x, map.height_at(target.x, target.y) + target_h, target.y)
	var best := Vector3.ZERO
	for step in 24:
		var ang := (step + 1) / 2 * 0.26 * (1 if step % 2 == 0 else -1)
		var d := dir.rotated(ang)
		var p := target + d * dist
		if not map.contains(p, 5.0) or map.inside_building(p, 2.0) or _in_tree(p, height):
			continue
		var c := Vector3(p.x, map.height_at(p.x, p.y) + height, p.y)
		var hit := main.get_world_3d().direct_space_state.intersect_ray(
			PhysicsRayQueryParameters3D.create(c, t3.lerp(c, 0.06 if dist < 30.0 else 0.02), 1))
		if hit.is_empty():
			best = c
			break
	if best == Vector3.ZERO:
		var p := target + dir * dist
		best = Vector3(p.x, map.height_at(p.x, p.y) + height + 15.0, p.y)
	cam.global_position = best
	cam.look_at(t3)
	await _shot(name)


## Tree crowns have no collision, so the line-of-sight ray misses them: check by distance.
func _in_tree(p: Vector2, height: float) -> bool:
	for t in map.trees:
		if Vector2(t.pos.x, t.pos.z).distance_to(p) < t.crown * 0.7 + 1.5 and height < t.trunk + t.crown:
			return true
	return false


func _stadium_poly() -> PackedVector2Array:
	for a in map.areas:
		if a.kind == "stadium":
			return a.polygon
	return PackedVector2Array()


func _centroid(poly: PackedVector2Array) -> Vector2:
	var c := Vector2.ZERO
	for p in poly:
		c += p
	return c / poly.size()


func _area(poly: PackedVector2Array) -> float:
	var a := 0.0
	for i in poly.size():
		a += poly[i].cross(poly[(i + 1) % poly.size()])
	return a * 0.5


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	await _frames(4)
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png(out_dir.path_join(name + ".png"))
	print("saved ", name)
