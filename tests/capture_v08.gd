extends SceneTree
## Screenshots of the v0.8.0 changes (needs a display):
##   godot --display-driver x11 --disable-vsync --script res://tests/capture_v08.gd -- <out_dir>
## The museum scale model and the short 3D captions on the islets.

var out_dir := "user://v08"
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
	main.get_node("HUD/Help").visible = false
	await _frames(30)
	main.get_node("HUD").visible = false
	cam = Camera3D.new()
	cam.cull_mask = 0xFFFFF & ~(1 << 19)
	cam.fov = 60
	main.add_child(cam)
	cam.current = true
	var mus := map.island("museum")
	var m: Vector2 = mus.center
	var mh := map.island_flat_half(mus)
	var y: float = mus.plateau
	await _look(Vector3(m.x, y + 45, m.y + mh.y + 15), Vector3(m.x, y, m.y - 3), "01_museum_overview")
	await _look(Vector3(m.x + 4, y + 9, m.y + 2), Vector3(m.x, y + 1, m.y - mh.y + 14), "02_model_from_south")
	await _look(Vector3(m.x - 6, y + 6, m.y - mh.y - 4), Vector3(m.x, y + 1, m.y - mh.y + 16), "03_model_from_north")
	await _look(Vector3(m.x - mh.x + 14, y + 2.5, m.y - 2), Vector3(m.x - mh.x + 14, y + 1.5, m.y + 12), "04_exhibits_west")
	await _look(Vector3(m.x + 12, y + 2.5, m.y - 2), Vector3(m.x + 18, y + 1.5, m.y + 12), "05_exhibits_east")
	var gym := map.island("gym")
	var g: Vector2 = gym.center
	var gh := map.island_flat_half(gym)
	await _look(Vector3(g.x - gh.x + 18, gym.plateau + 5, g.y + 4), Vector3(g.x - gh.x + 18, gym.plateau + 1, g.y - gh.y + 6), "06_gym")
	var zoo := map.island("zoo")
	var z: Vector2 = zoo.center
	var zh := map.island_flat_half(zoo)
	await _look(Vector3(z.x - 20, zoo.plateau + 3, z.y - zh.y - 2), Vector3(z.x - 20, zoo.plateau + 1, z.y - zh.y + 10), "07_zoo")
	await _look(Vector3(z.x - zh.x + 30, zoo.plateau + 3, z.y - 6), Vector3(z.x - zh.x + 34, zoo.plateau + 0.8, z.y + 4), "08_zoo_materials")
	quit()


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
