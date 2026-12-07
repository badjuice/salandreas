extends SceneTree
## v0.15 world (needs a display): the palm islet with its lawn chair and cocktail, the radar
## cube on Morro Curral, the new antennas, a teleport pad with its prompt, the yellow ladder,
## the stadium car park, the booth glass before and after breaking, the money in the HUD.
##   godot --display-driver x11 --disable-vsync --resolution 1600x900 --script res://tests/capture_v15.gd -- <out_dir>

var out_dir := "user://v15"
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
	cam = Camera3D.new()
	cam.fov = 55.0
	main.add_child(cam)
	var world: Node3D = main.get_node("World")
	await _frames(60)

	# 0. a town street: asphalt, calçada and cobbled sidewalks, grid walls by height
	var shots := 0
	for road in map.roads:
		if shots >= 2 or not road.sidewalk or float(road.width) < 6.0:
			continue
		var pts: PackedVector3Array = road.points
		if pts.size() < 4:
			continue
		var a: Vector3 = pts[pts.size() / 2]
		var b: Vector3 = pts[pts.size() / 2 + 1]
		var dir := (b - a).normalized()
		var side := dir.cross(Vector3.UP).normalized()
		if map.buildings_near(Vector2(a.x, a.z), 25.0).size() < 6:
			continue
		player.teleport(a + side * 3.0 + Vector3.UP, 0.0)
		await _frames(40)
		_look(a - dir * 6.0 + side * (float(road.width) * 0.5 - 0.5) + Vector3.UP * 1.7, a + dir * 14.0 + side * 2.0 + Vector3.UP * 1.0)
		await _frames(10)
		await _shot("00_street_%d" % shots)
		shots += 1

	# 1. the palm islet
	var isl := map.island("palm")
	var chair: Node3D = world.find_child("LawnChair", true, false)
	if chair:
		var c := chair.global_position
		player.teleport(c + Vector3(6, 1, 6), 0.0)
		await _frames(30)
		_look(Vector3(isl.center.x, 0, isl.center.y) + Vector3(-38, 14, 30), Vector3(isl.center.x, 2, isl.center.y))
		await _frames(10)
		await _shot("01_palm_islet")
		_look(c + Vector3(1.6, 1.3, 2.6), c + Vector3(0.6, 0.45, 0.2))
		await _frames(5)
		await _shot("02_lawn_chair_cocktail")
		_look(c + Vector3(1.3, 0.75, 0.75), c + Vector3(1.05, 0.58, 0.35))
		cam.fov = 35.0
		await _frames(5)
		await _shot("03_cocktail")
		cam.fov = 55.0

	# 2. radar cube and antennas
	var dish: Node3D = world.find_child("RadarDish", true, false)
	if dish:
		var d := dish.global_position
		player.teleport(d + Vector3(30, 0, 30), 0.0)
		await _frames(30)
		_look(d + Vector3(22, 6, 18), d - Vector3(0, 3, 0))
		await _frames(20)
		await _shot("04_radar_cube")
		_look(d + Vector3(-45, 25, 50), d - Vector3(0, 6, 0))
		await _frames(30)
		await _shot("05_antenna_farm")
		# the ladder up its back wall
		var lad: Node3D = null
		for l in get_nodes_in_group("ladder"):
			if lad == null or (l as Node3D).global_position.distance_to(d) < lad.global_position.distance_to(d):
				lad = l
		if lad:
			var nrm: Vector3 = lad.get_meta("normal")
			var b := lad.global_position
			_look(b + nrm * 5.0 + Vector3.UP * 3.0 + nrm.cross(Vector3.UP) * 2.5, b + Vector3.UP * 3.0)
			await _frames(5)
			await _shot("06_ladder")

	# 3. a teleport pad: the prompt
	var pads := []
	for n in world.find_children("Pad_*", "Area3D", true, false):
		pads.append(n)
	if not pads.is_empty():
		var pad: Area3D = pads[0]
		for p in pads:
			if (p as Node).get_parent().name == "TownPads":
				pad = p
				break
		cam.current = false
		player.teleport(pad.global_position + Vector3(0, 0.2, 3.0), 0.0)
		await _frames(30)
		player.teleport(pad.global_position + Vector3(0, -0.3, 0), 0.0)
		player.camera_rig.snap_behind(PI)
		await _frames(40)
		await _shot("07_pad_prompt")
		player.use_input = true
		await _frames(3)
		player.use_input = false
		await _frames(60)
		await _shot("08_teleported")

	# 4. the stadium car park
	var lot := StadiumBuilder.parking_lot(map)
	if not lot.is_empty():
		var lc := Vector2.ZERO
		for q: Vector2 in lot.poly:
			lc += q
		lc /= (lot.poly as PackedVector2Array).size()
		var at := Vector3(lc.x, map.height_at(lc.x, lc.y), lc.y)
		player.teleport(at + Vector3(0, 1, 0), 0.0)
		await _frames(60)
		_look(at + Vector3(35, 28, 35), at)
		await _frames(10)
		await _shot("09_car_park")

	# 5. the booth glass
	var panes := []
	for n in world.find_children("Glass*", "StaticBody3D", true, false):
		if n is BreakableGlass:
			panes.append(n)
	if not panes.is_empty():
		var g: BreakableGlass = panes[1] if panes.size() > 1 else panes[0]
		var fwd := g.global_basis.z
		var at := g.global_position
		player.teleport(at - fwd * 1.2 - Vector3.UP * 0.6, 0.0)
		await _frames(30)
		_look(at + fwd * 4.0 + Vector3.UP * 0.5, at - fwd * 2.0)
		await _frames(5)
		await _shot("10_booth_glass")
		for p: BreakableGlass in panes:
			p.shatter()
		await _frames(8)
		await _shot("11_booth_glass_broken")

	# 6. dev islets: zoo vehicles and swatches, museum second row, gym ramps
	var zoo := map.island("zoo")
	if not zoo.is_empty():
		var zh := map.island_flat_half(zoo)
		var zc := Vector3(zoo.center.x, float(zoo.plateau), zoo.center.y)
		player.teleport(zc + Vector3(0, 0.5, -12), 0.0)
		await _frames(40)
		_look(zc + Vector3(-zh.x + 20.0, 9.0, -22.0), zc + Vector3(-zh.x + 26.0, 0.0, -5.0))
		await _frames(10)
		await _shot("13_zoo_vehicles_textures")
	var mus := map.island("museum")
	if not mus.is_empty():
		var mh := map.island_flat_half(mus)
		var mc := Vector3(mus.center.x, float(mus.plateau), mus.center.y)
		player.teleport(mc + Vector3(0, 0.5, 0), 0.0)
		await _frames(40)
		_look(mc + Vector3(-mh.x + 36.0, 5.0, 6.0), mc + Vector3(-mh.x + 36.0, 0.5, 18.0))
		await _frames(10)
		await _shot("14_museum_row2")
	var rs := GymBuilder.ramp_spot(map)
	if rs != Vector3.INF:
		player.teleport(rs + Vector3(-10, 0.5, 8), 0.0)
		await _frames(40)
		_look(rs + Vector3(-14.0, 6.0, 12.0), rs + Vector3(2.0, 0.5, 0.0))
		await _frames(10)
		await _shot("15_gym_ramps")

	# 7. the money
	cam.current = false
	player.stats.money = 17438
	await _frames(240)
	var img := root.get_viewport().get_texture().get_image()
	img.get_region(Rect2i(img.get_width() - 520, 0, 520, 200)).save_png(out_dir.path_join("12_money.png"))
	print("done")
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
