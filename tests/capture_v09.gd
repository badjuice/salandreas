extends SceneTree
## Fog and render distance, before and after (needs a display):
##   godot --display-driver x11 --disable-vsync --script res://tests/capture_v09.gd -- <out_dir>
## Each view is shot and timed twice: the old look (exponential fog, 1500 m far plane) and the
## new one (depth fog, opaque at main.gd's VIEW_DISTANCE).

const FRAMES := 60
var out_dir := "user://v09"
var map := MapData.new()
var main: Node3D
var env: Environment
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
	(main.get_node("Player") as Player).use_device_input = false
	env = main.get_node("WorldEnvironment").environment
	for k in ["fog_mode", "fog_density", "fog_light_color", "fog_sky_affect", "fog_light_energy", "fog_sun_scatter", "fog_depth_end"]:
		_saved[k] = env.get(k)
	await _frames(30)
	main.get_node("HUD").visible = false
	cam = Camera3D.new()
	cam.cull_mask = 0xFFFFF & ~(1 << 19)
	cam.fov = 70
	main.add_child(cam)
	cam.current = true
	var tower := Vector2.ZERO
	var town := Vector2.ZERO
	for b in map.buildings:
		town += b.center
		if b.get("kind", "") == "tower":
			tower = b.center
	town /= map.buildings.size()
	var th := map.height_at(town.x, town.y)
	var views := [
		["aerial", Vector3(town.x, th + 70, town.y + 420), Vector3(town.x, th, town.y - 100)],
		["summit", Vector3(tower.x + 12, map.height_at(tower.x + 12, tower.y) + 25, tower.y), Vector3(town.x, th, town.y)],
		["street", Vector3(town.x, th + 2.0, town.y), Vector3(town.x + 100, th + 2, town.y + 20)],
		["from_museum", Vector3(238, 12, 740), Vector3(town.x, th + 10, town.y)],
	]
	for v in views:
		cam.global_position = v[1]
		cam.look_at(v[2])
		_old()
		await _shot(v[0] + "_before")
		_new()
		await _shot(v[0] + "_after")
	quit()


func _old() -> void:
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_density = 0.0006
	env.fog_light_color = Color(0.84, 0.85, 0.86)
	env.fog_sky_affect = 0.1
	env.fog_light_energy = 1.0
	env.fog_sun_scatter = 0.0
	cam.far = 1500.0


var _saved := {}

func _new() -> void:
	for k in _saved:
		env.set(k, _saved[k])
	cam.far = main.VIEW_DISTANCE


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	await _frames(10)
	var t0 := Time.get_ticks_usec()
	await _frames(FRAMES)
	var ms := (Time.get_ticks_usec() - t0) / 1000.0 / FRAMES
	print("[view] %-20s %6.1f ms (%3.0f fps)  %5d draw calls  %6.0fk triangles" % [name, ms, 1000.0 / ms,
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000.0])
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png(out_dir.path_join(name + ".png"))
