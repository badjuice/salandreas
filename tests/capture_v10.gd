extends SceneTree
## HUD, help and stats panels, neighbourhood text, big map, WASTED (needs a display):
##   godot --display-driver x11 --disable-vsync --script res://tests/capture_v10.gd -- <out_dir>

var out_dir := "user://v10"
var main: Node3D
var player: Player


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	player = main.get_node("Player")
	player.use_device_input = false
	await _frames(60)
	var st := player.stats
	st.set_armor(65.0)
	st.add_money(1250)
	await _frames(90)
	await _shot("01_hud_street")
	st.set_wanted(3)
	st.damage(85.0)       # armour first, then health
	await _frames(100)
	await _shot("02_hud_wanted_hurt")
	# fighting stance, punch, kick
	player.lock_input = true
	await _frames(40)
	await _shot("02b_stance")
	player.attack_input = true
	await _frames(2)
	player.attack_input = false
	await _frames(9)
	await _shot("02c_punch")
	await _frames(40)
	player.use_input = true
	await _frames(2)
	player.use_input = false
	await _frames(21)
	await _shot("02d_kick")
	await _frames(40)
	player.lock_input = false
	await _frames(20)
	# swimming: O2 bar
	player.teleport(Vector3(60, 0.5, 520))
	await _frames(40)
	player.crouch_input = true
	await _frames(3)
	player.crouch_input = false
	await _frames(240)
	await _shot("03_hud_diving")
	# big map
	player.teleport(main.hospital_spawn().origin)
	await _frames(30)
	var big: Node = main.get_node("BigMap")
	big.show_map()
	await _frames(30)
	await _shot("04_big_map")
	big.close()
	# WASTED
	st.set_health(0.0)
	await _frames(120)
	await _shot("05_wasted")
	await _frames(120)
	await _shot("05b_wasted_later")
	await _frames(300)
	await _shot("06_respawned_hospital")
	# islets from above and the sea bed with boulders (free camera, HUD hidden)
	main.get_node("HUD").visible = false
	var map := MapData.new()
	map.load_dir("res://data/espargos")
	var cam := Camera3D.new()
	cam.cull_mask = 0xFFFFF & ~(1 << 19)
	cam.far = 1500.0
	main.add_child(cam)
	cam.current = true
	var zoo: Dictionary = map.island("zoo")
	var zc: Vector2 = zoo.center
	main.env.fog_enabled = false
	cam.global_position = Vector3(zc.x, 330, zc.y + 330)
	cam.look_at(Vector3(zc.x, 0, zc.y + 20))
	await _frames(30)
	await _shot("07_islets_aerial")
	main.env.fog_enabled = true
	# the deepest boulder-y spot near the zoo islet
	var best := Vector2.ZERO
	var best_d := 0.0
	for n in main.find_children("BoulderBody_*", "StaticBody3D", true, false):
		for col in n.get_children():
			var q := Vector2((col as Node3D).global_position.x, (col as Node3D).global_position.z)
			var d := map.sea_level - map.height_at(q.x, q.y)
			if d > best_d and q.distance_to(zc) < 260.0 and d < 12.0:
				best_d = d
				best = q
	var gy := map.height_at(best.x, best.y)
	cam.global_position = Vector3(best.x + 14.0, gy + 3.5, best.y + 14.0)
	cam.look_at(Vector3(best.x, gy + 1.0, best.y))
	await _frames(40)
	await _shot("08_sea_bed_boulders")
	quit()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png(out_dir.path_join(name + ".png"))
	print("[shot] ", name)
