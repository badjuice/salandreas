extends SceneTree
## Screenshots of the v0.7.0 changes (needs a display):
##   godot --display-driver x11 --disable-vsync --script res://tests/capture_v07.gd -- <out_dir>
## 3D text and fitted boards on the islets, the big map (M).

var out_dir := "user://v07"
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
	# big map in town, then zoomed out
	var big: BigMap = main.get_node("BigMap")
	big.show_map()
	await _frames(10)
	await _shot("01_big_map")
	big._size = 1500.0
	big._update_camera()
	await _frames(5)
	await _shot("02_big_map_zoomed_out")
	big.close()
	# islets
	main.get_node("HUD").visible = false
	cam = Camera3D.new()
	cam.cull_mask = 0xFFFFF & ~(1 << 19)
	cam.fov = 60
	main.add_child(cam)
	cam.current = true
	var gym := map.island("gym")
	var g: Vector2 = gym.center
	var gh := map.island_flat_half(gym)
	await _look(Vector3(g.x - gh.x + 18, gym.plateau + 5, g.y + 4), Vector3(g.x - gh.x + 18, gym.plateau + 1, g.y - gh.y + 6), "03_gym_3d_text")
	var zoo := map.island("zoo")
	var z: Vector2 = zoo.center
	var zh := map.island_flat_half(zoo)
	await _look(Vector3(z.x - 20, zoo.plateau + 3, z.y - zh.y - 2), Vector3(z.x - 20, zoo.plateau + 1, z.y - zh.y + 10), "04_zoo_3d_text")
	var mus := map.island("museum")
	var m: Vector2 = mus.center
	var mh := map.island_flat_half(mus)
	for i in 3:
		var bx := m.x - mh.x + 3 + i * 8.0
		await _look(Vector3(bx, mus.plateau + 2.0, m.y - mh.y - 3.2), Vector3(bx, mus.plateau + 1.8, m.y - mh.y + 3), "05_museum_board_%d" % i)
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
