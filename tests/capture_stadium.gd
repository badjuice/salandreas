extends SceneTree
## Stadium views (needs a display):
##   godot --display-driver x11 --disable-vsync --script res://tests/capture_stadium.gd -- <out_dir>

var out_dir := "user://stadium"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run.call_deferred()


func _run() -> void:
	var map := MapData.new()
	map.load_dir("res://data/espargos")
	var L := StadiumBuilder.layout(map)
	var main: Node3D = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	(main.get_node("Player") as Player).use_device_input = false
	await _frames(30)
	main.get_node("HUD").visible = false
	var cam := Camera3D.new()
	cam.cull_mask = 0xFFFFF & ~(1 << 19)
	cam.fov = 70
	main.add_child(cam)
	cam.current = true
	var F: float = L.floor
	var P := func(u: float, d: float, y: float) -> Vector3:
		var p := StadiumBuilder._p(L, u, d)
		return Vector3(p.x, y, p.y)
	var c: Vector2 = L.c
	var gy := map.height_at(c.x, c.y)
	var mid: float = (L.d_front + L.d_back) * 0.5
	var views := [
		["01_aerial", P.call(0, -110, gy + 70), Vector3(c.x, gy, c.y)],
		["02_stand_from_pitch", P.call(10, -10, gy + 1.7), P.call(0, L.d_front, F + 6)],
		["03_tunnel_mouth", P.call(-6, L.d_front - 12, F + 1.7), P.call(0, L.d_front, F + 1.5)],
		["04_players_entrance", P.call(4, L.d_back + 14, F + 1.7), P.call(0, L.d_back, F + 2.0)],
		["05_corridor", P.call(0, L.d_back - 1.0, F + 1.6), P.call(0, L.d_front, F + 1.4)],
		["06_locker_room", P.call(-3.5, mid + 4, F + 1.7), P.call(-13, mid - 2, F + 1.0)],
		["07_booth", P.call(-20, L.d_back - 6, F + 14), P.call(0, L.d_back - 2, F + 12)],
		["08_on_the_stand", P.call(-30, L.d_front + 6, F + 8), Vector3(c.x, gy, c.y)],
		["09_gate", Vector3(0, 0, 0), Vector3(0, 0, 0)],
	]
	for v in views:
		if v[0] == "09_gate":
			continue
		cam.global_position = v[1]
		cam.look_at(v[2])
		await _frames(20)
		await RenderingServer.frame_post_draw
		root.get_viewport().get_texture().get_image().save_png(out_dir.path_join(v[0] + ".png"))
		print("[shot] ", v[0])
	quit()


func _frames(n: int) -> void:
	for i in n:
		await process_frame
