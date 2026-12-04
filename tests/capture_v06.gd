extends SceneTree
## Screenshots of the v0.6.0 changes (needs a display):
##   godot --display-driver x11 --disable-vsync --script res://tests/capture_v06.gd -- <out_dir>
## Shimmy sequence on the gym ledge, the minimap in town, the dev menu tabs.

var out_dir := "user://v06"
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
	await _frames(30)
	# minimap and HUD in town
	main.get_node("HUD/Help").visible = false
	await _frames(30)
	await _shot("01_town_minimap")
	# shimmy along the gym ledge
	var m: Node3D = main.find_child("hang_2_60", true, false)
	var d2: Vector2 = m.get_meta("dir")
	player.teleport(m.global_position + Vector3(0, 0.3, 0), atan2(-d2.x, -d2.y))
	await _frames(20)
	var b := player.camera_rig.yaw_basis()
	var d := Vector3(d2.x, 0, d2.y)
	player.move_input = Vector2(d.dot(b.x), d.dot(-b.z))
	await _frames(20)
	player.jump_input = true
	await _frames(10)
	player.move_input = Vector2.ZERO
	await _frames(5)
	player.jump_input = false
	await _frames(40)
	player.camera_rig.rotate_by(Vector2(0.0, 0.2))
	player.move_input = Vector2(1, 0)
	var rate := player.shimmy_speed / player.shimmy_step
	var cycle := int(60.0 / rate)
	for i in 4:
		await _frames(cycle / 4)
		await _shot("02_shimmy_%d" % i)
	player.move_input = Vector2.ZERO
	await _frames(40)
	# dev menu
	var dev: DevMenu = main.get_node("DevMenu")
	dev.toggle()
	await _frames(10)
	var tabs: TabContainer = dev.find_children("*", "TabContainer", true, false)[0]
	for i in tabs.get_tab_count():
		tabs.current_tab = i
		await _frames(15)
		await _shot("03_dev_menu_%s" % tabs.get_tab_title(i).to_lower())
	dev.toggle()
	# cheats: teleport to the summit, then fly up with noclip
	dev.teleport_to("summit")
	await _frames(60)
	await _shot("04_teleport_summit")
	player.set_noclip(true)
	player.jump_input = true
	await _frames(90)
	player.jump_input = false
	await _shot("05_noclip_above_summit")
	player.set_noclip(false)
	quit()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	await _frames(4)
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png(out_dir.path_join(name + ".png"))
	print("saved ", name)
