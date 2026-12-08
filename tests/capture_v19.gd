extends SceneTree
## Screenshots for v0.19: the centre dot, hit markers (hit, headshot, kill, headshot kill),
## wanted stars (hidden at zero, white while blinking), the purple location name, the 50 cm
## wall squares, the museum model without the vehicle legend, the new north of town from the
## air. With a second argument "hud" only the HUD shot is taken (to compare window sizes).
##   godot --display-driver x11 --resolution 1600x900 --script res://tests/capture_v19.gd -- <outdir> [hud]

var main: Node3D
var player: Player
var cam: Camera3D
var out_dir := "user://captures"
var hud_only := false


func _initialize() -> void:
	TrafficManager.in_scripts = true
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	hud_only = args.size() > 1 and args[1] == "hud"
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	player = main.get_node("Player")
	player.use_device_input = false
	cam = Camera3D.new()
	main.add_child(cam)
	await _frames(120)
	var st := player.stats
	st.god_mode = true
	var wanted: Wanted = main.get_node("Wanted")
	wanted.set_physics_process(false)
	st.give_weapon("pistol", 68)
	st.set_weapon("pistol")
	await _frames(30)
	var size := root.get_window().size
	await _shot("v19_dot_%dx%d" % [size.x, size.y])
	if hud_only:
		quit()
		return
	# hit markers over the aiming reticle
	var cross: Crosshair = main.get_node("HUD/Crosshair")
	player.lock_input = true
	await _frames(30)
	for kind in ["hit", "head", "kill", "head_kill"]:
		cross.show_marker(kind)
		await _frames(2)
		await _shot("v19_marker_" + kind)
		await _frames(30)
	player.lock_input = false
	# wanted stars: blinking white
	st.set_wanted(3)
	var hud: Node = main.get_node("HUD/GameHud") if main.has_node("HUD/GameHud") else _find(main.get_node("HUD"), "GameHud")
	await _frames(10)
	Engine.time_scale = 0.0           # hold the blink (the flash timer runs on game time)
	hud.set("_star_flash", 0.1)
	for i in 3:
		await process_frame
	await _shot("v19_stars_white")
	hud.set("_star_flash", 0.0)
	for i in 3:
		await process_frame
	await _shot("v19_stars_gold")
	Engine.time_scale = 1.0
	st.set_wanted(0)
	# a new neighbourhood: the name in purple
	var w := _north_wall()
	if not w.is_empty():
		player.teleport((w.at as Vector3) + (w.normal as Vector3) * 7.0 + Vector3.UP * 0.5, 0.0)
	await _frames(150)
	await _shot("v19_location_purple")
	# wall squares close up: the long side of a building in the new north
	if not w.is_empty():
		var at: Vector3 = w.at
		var n: Vector3 = w.normal
		player.teleport(at + n * 7.0 + Vector3.UP * 0.5, 0.0)
		await _frames(40)
		_look(at + n * 4.0 + Vector3.UP * 1.0, at + Vector3.UP * 1.6)
		await _frames(5)
		await _shot("v19_wall_squares")
		cam.current = false
		await _frames(5)
		await _shot("v19_north_street")
	# the museum model
	var mm := main.find_child("MuseumMesh", true, false) as MeshInstance3D
	if mm:
		var box := mm.global_transform * mm.get_aabb()
		var c := box.get_center()
		player.teleport(c + Vector3(0, 2.0, box.size.z * 0.6), 0.0)
		await _frames(40)
		_look(c + Vector3(0, box.size.y * 0.5 + 10.0, box.size.z * 0.35), c)
		await _frames(10)
		await _shot("v19_museum_model")
	# the north of town from the air, without the dust haze
	var env := (main.find_child("WorldEnvironment", true, false) as WorldEnvironment)
	if env and env.environment:
		env.environment.fog_enabled = false
		env.environment.volumetric_fog_enabled = false
	var n0 := _north_spot()
	if not w.is_empty():
		player.teleport((w.at as Vector3) + (w.normal as Vector3) * 7.0 + Vector3.UP * 0.5, 0.0)
	await _frames(60)
	_look(n0 + Vector3(0, 380, 520), n0 + Vector3(0, 0, -100))
	await _frames(30)
	await _shot("v19_north_air")
	_look(n0 + Vector3(0, 700, 1500), n0 + Vector3(0, 0, 500))
	await _frames(30)
	await _shot("v19_town_air_from_south")
	quit()


## The middle of the new north: the buildings of the northern exports (z well north of the
## old town), their centre.
func _north_buildings() -> Array:
	var b: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/espargos/buildings.json"))
	var lm: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/espargos/landmarks.json"))
	var esp := Vector2.ZERO
	for pl in lm.places:
		if pl.name == "Espargos":
			esp = Vector2(pl.pos[0], pl.pos[1])
	var out := []
	for x in b:
		var c := Vector2.ZERO
		for q in x.footprint:
			c += Vector2(q[0], q[1])
		c /= x.footprint.size()
		if c.y < esp.y - 550.0 and c.y > esp.y - 1000.0 and absf(c.x - esp.x) < 500.0:
			out.append({"c": c, "fp": x.footprint})
	return out


func _north_spot() -> Vector3:
	var nb := _north_buildings()
	var c := Vector2.ZERO
	for x in nb:
		c += x.c
	c /= maxf(1.0, nb.size())
	var map := MapData.new()
	map.load_dir("res://data/espargos")
	return Vector3(c.x, map.height_at(c.x, c.y) + 1.0, c.y)


## The longest wall of a northern building near the middle, and which way it faces.
func _north_wall() -> Dictionary:
	var nb := _north_buildings()
	var spot := _north_spot()
	var best := {}
	var bd := INF
	for x in nb:
		var d: float = (x.c as Vector2).distance_to(Vector2(spot.x, spot.z))
		if d >= bd:
			continue
		var fp: Array = x.fp
		var a0 := Vector2.ZERO
		var a1 := Vector2.ZERO
		for i in fp.size():
			var p0 := Vector2(fp[i][0], fp[i][1])
			var p1 := Vector2(fp[(i + 1) % fp.size()][0], fp[(i + 1) % fp.size()][1])
			if p0.distance_to(p1) > a0.distance_to(a1):
				a0 = p0
				a1 = p1
		if a0.distance_to(a1) < 8.0:
			continue
		var m := (a0 + a1) * 0.5
		var n := Vector2(a1.y - a0.y, a0.x - a1.x).normalized()
		if n.dot(m - (x.c as Vector2)) < 0.0:
			n = -n
		var map := MapData.new()
		map.load_dir("res://data/espargos")
		bd = d
		best = {"at": Vector3(m.x, map.height_at(m.x + n.x * 2.0, m.y + n.y * 2.0), m.y), "normal": Vector3(n.x, 0, n.y)}
	return best


func _find(n: Node, cls: String) -> Node:
	for c in n.get_children():
		if c.get_script() and (c.get_script() as Script).get_global_name() == cls:
			return c
	return null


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
