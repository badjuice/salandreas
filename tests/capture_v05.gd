extends SceneTree
## Screenshots of the v0.5.0 features (needs a display):
##   godot --display-driver x11 --script res://tests/capture_v05.gd -- <out_dir>

var out_dir := "user://v05"
var map := MapData.new()
var main: Node3D
var cam: Camera3D
var player: Player
var late_only := false     # second arg "late": only the vegetation, museum board and player shots


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	late_only = args.size() > 1 and args[1] == "late"
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run.call_deferred()


func _run() -> void:
	map.load_dir("res://data/espargos")
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	player = main.get_node("Player")
	player.use_device_input = false
	cam = Camera3D.new()
	cam.cull_mask = 0xFFFFF & ~(1 << 19)
	cam.far = 4000
	cam.fov = 60
	main.add_child(cam)
	cam.current = true
	main.get_node("HUD").visible = false
	await _frames(20)
	var env: Environment = main.get_node("WorldEnvironment").environment

	if late_only:
		await _late()
		quit()
		return
	# whole map with the islands
	env.fog_enabled = false
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = maxf(map.size.x, map.size.y)
	var mid := map.origin + map.size * 0.5
	cam.global_transform = Transform3D(Basis.from_euler(Vector3(-PI / 2, 0, 0)), Vector3(mid.x, 600, mid.y))
	await _shot("00_map_with_islands")
	cam.projection = Camera3D.PROJECTION_PERSPECTIVE
	env.fog_enabled = true

	var br: Dictionary = map.bridges[0]
	var bm: Vector3 = (br.a + br.b) * 0.5
	await _look(bm + Vector3(170, 45, -40), bm + Vector3(0, 10, 30), "01_suspension_bridge")
	await _look(br.a + Vector3(-6, 3, -6), br.b + Vector3(0, 6, 0), "02_bridge_deck")
	for kind in ["gym", "zoo", "museum"]:
		var isl := map.island(kind)
		var c: Vector2 = isl.center
		await _look(Vector3(c.x + 55, isl.plateau + 45, c.y + 75), Vector3(c.x, isl.plateau, c.y), "03_%s_overview" % kind)
	var gym := map.island("gym")
	var g: Vector2 = gym.center
	var gh := map.island_flat_half(gym)
	await _look(Vector3(g.x - gh.x + 18, gym.plateau + 7, g.y + 8), Vector3(g.x - gh.x + 18, gym.plateau + 1, g.y - gh.y + 6), "04_gym_metrics")
	var zoo := map.island("zoo")
	var z: Vector2 = zoo.center
	var zh := map.island_flat_half(zoo)
	await _look(Vector3(z.x - 10, zoo.plateau + 4, z.y - zh.y + 12), Vector3(z.x - 25, zoo.plateau + 1.5, z.y - zh.y + 24), "05_zoo_animations")
	await _look(Vector3(z.x - 20, zoo.plateau + 5, z.y - zh.y - 2), Vector3(z.x - 20, zoo.plateau + 2, z.y - zh.y + 10), "06_zoo_vegetation")
	await _look(Vector3(z.x - zh.x + 18, zoo.plateau + 4, z.y - 4), Vector3(z.x - zh.x + 18, zoo.plateau, z.y + 6), "07_zoo_materials")
	await _look(Vector3(z.x + 22, zoo.plateau + 10, z.y - 12), Vector3(z.x + 22, zoo.plateau + 3, z.y + 8), "08_zoo_town_props")
	var mus := map.island("museum")
	var m: Vector2 = mus.center
	var mh := map.island_flat_half(mus)
	await _look(Vector3(m.x - mh.x + 3, mus.plateau + 2.2, m.y - mh.y - 3.5), Vector3(m.x - mh.x + 3, mus.plateau + 1.8, m.y - mh.y + 3), "09_museum_board")
	await _look(Vector3(m.x - 10, mus.plateau + 8, m.y - 10), Vector3(m.x - 10, mus.plateau + 1, m.y + 6), "10_museum_exhibits")

	# summit antennas and the wall along the summit road
	var tower := {}
	for b in map.buildings:
		if b.kind == "tower":
			tower = b
	var tc: Vector2 = tower.center
	await _look(Vector3(tc.x + 70, map.height_at(tc.x, tc.y) + 35, tc.y + 50), Vector3(tc.x, map.height_at(tc.x, tc.y) + 12, tc.y), "11_antenna_farm")
	if not map.summit_walls.is_empty():
		var pts: PackedVector3Array = map.summit_walls[0].points
		var p0 := pts[pts.size() / 3]
		var p1 := pts[pts.size() / 3 + 8]
		var d := (p1 - p0).normalized()
		await _look(p0 - d * 6 + Vector3(0, 2.2, 0) + d.cross(Vector3.UP) * 2.0, p1 + Vector3(0, 0.5, 0), "12_summit_road_wall")

	# a street with alley walls and different house heights
	var best: Dictionary = map.alley_walls[0]
	var best_n := 0
	for w in map.alley_walls:
		var n := 0
		for o in map.alley_walls:
			if o.a.distance_to(w.a) < 25.0:
				n += 1
		if n > best_n:
			best_n = n
			best = w
	var wa: Vector2 = best.a
	var wb: Vector2 = best.b
	var wn := (wb - wa).normalized().orthogonal()
	var wm := (wa + wb) * 0.5
	if map.inside_building(wm + wn * 4.0):
		wn = -wn
	var eye := wm + wn * 9.0 + (wb - wa).normalized() * 6.0
	await _look(Vector3(eye.x, map.height_at(eye.x, eye.y) + 1.8, eye.y), Vector3(wm.x, best.base + 1.8, wm.y), "13_alley_walls_street")
	await _look(Vector3(wm.x + 60, best.base + 45, wm.y + 60), Vector3(wm.x, best.base, wm.y), "14_house_heights")

	await _late()
	quit()


func _late() -> void:
	var mus := map.island("museum")
	var m: Vector2 = mus.center
	var mh := map.island_flat_half(mus)
	await _look(Vector3(m.x - mh.x + 3, mus.plateau + 2.2, m.y - mh.y - 3.5), Vector3(m.x - mh.x + 3, mus.plateau + 1.8, m.y - mh.y + 3), "09_museum_board")
	var gym := map.island("gym")
	var g: Vector2 = gym.center
	# vegetation variety in the wild south-west
	# wild ground: on land, low, no houses within 70 m
	var vp := Vector2.ZERO
	var best_h := INF
	for i in 60:
		for j in 60:
			var q := map.origin + Vector2(map.size.x * (0.1 + 0.8 * i / 60.0), map.size.y * (0.05 + 0.6 * j / 60.0))
			var h := map.height_at(q.x, q.y)
			if h < map.sea_level + 3.0 or map.on_dev_island(q, 0.5) or not map.buildings_near(q, 70.0).is_empty():
				continue
			var slope := absf(map.height_at(q.x + 4, q.y) - h) + absf(map.height_at(q.x, q.y + 4) - h)
			if slope < best_h:
				best_h = slope
				vp = q
	await _look(Vector3(vp.x - 12, map.height_at(vp.x, vp.y) + 9.0, vp.y - 6), Vector3(vp.x + 20, map.height_at(vp.x + 20, vp.y + 10), vp.y + 10), "15_vegetation")

	# underwater: next to a school of fish
	var fish: Node3D = null
	for n in main.find_children("Fish_*", "", true, false):
		fish = n
		break
	if fish:
		player.teleport(fish.global_position + Vector3(0, 0, 6), 0.0)
		player.set_physics_process(false)
		await _look(fish.global_position + Vector3(4, 0.5, 6), fish.global_position + Vector3(0, -0.5, 0), "16_underwater_fish")
		player.set_physics_process(true)

	# the player: hang, crouch, vault, swim (player camera)
	cam.current = false
	player.camera_rig.camera.current = true
	print("pose")
	await _gym_pose("hang_2_60", "17_player_hanging")
	print("pose")
	await _gym_pose("tunnel_1_25", "18_player_crouch")
	print("pose")
	await _gym_pose("vault_1_00", "19_player_vault_spin")
	var sw := g + Vector2(9.0, gym.radii.y + 30.0)
	player.teleport(Vector3(sw.x, -0.5, sw.y), PI)
	await _frames(90)
	player.move_input = Vector2(0, 1)
	await _frames(40)
	await _shot("20_player_swimming")
	player.move_input = Vector2.ZERO
	player.crouch_input = true
	await _frames(3)
	player.crouch_input = false
	player.camera_rig.rotate_by(Vector2(0, 0.3))
	await _frames(70)
	await _shot("21_player_diving")


func _gym_pose(case_name: String, shot: String) -> void:
	var m: Node3D = main.find_child(case_name, true, false)
	var d2: Vector2 = m.get_meta("dir")
	player.teleport(m.global_position + Vector3(0, 0.3, 0), atan2(-d2.x, -d2.y))
	player.camera_rig.rotate_by(Vector2(-0.8, 0.1))
	await _frames(20)
	var b := player.camera_rig.yaw_basis()
	var d := Vector3(d2.x, 0, d2.y)
	player.move_input = Vector2(d.dot(b.x), d.dot(-b.z))
	match m.get_meta("kind"):
		"hang":
			await _frames(20)
			player.jump_input = true
			await _frames(10)
			player.move_input = Vector2.ZERO
			await _frames(5)
			player.jump_input = false
			await _frames(40)
		"tunnel":
			player.crouch_input = true
			await _frames(3)
			player.crouch_input = false
			await _frames(40)
		"vault":
			player.sprint_input = true
			await _frames(12)
			player.jump_input = true
			await _frames(18)
	await _shot(shot)
	player.move_input = Vector2.ZERO
	player.jump_input = false
	player.sprint_input = false
	await _frames(40)


func _look(from: Vector3, to: Vector3, name: String) -> void:
	cam.global_position = from
	cam.look_at(to)
	await _shot(name)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	await _frames(6)
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png(out_dir.path_join(name + ".png"))
	print("saved ", name)
