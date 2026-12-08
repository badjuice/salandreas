extends SceneTree
## v0.16.1 shots (needs a display): the SA-style HUD (rounded weapon slot, thin bars, armour
## over health), aiming over the right and the left shoulder (Shift), the sniper zoomed in with
## the wheel, the speedometer while driving. Also checks that Tab only toggles the dev menu.
##   godot --display-driver x11 --disable-vsync --resolution 1600x900 --script res://tests/capture_v16b.gd -- <out_dir>

var out_dir := "user://v16b"
var main: Node3D
var player: Player
var fails := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	TrafficManager.in_scripts = true
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	player = main.get_node("Player")
	player.use_device_input = false
	main.get_node("HUD/Help").visible = false
	await _frames(90)
	var st := player.stats
	st.god_mode = true
	st.armor = 60.0
	st.health = 70.0
	st.give_weapon("pistol", 60)
	st.give_weapon("sniper", 20)
	st.set_weapon("pistol")
	await _frames(10)
	await _shot("01_hud")

	# aim over the right shoulder, then Shift: the left one
	player.lock_input = true
	await _frames(40)
	await _shot("02_aim_right")
	player.sprint_input = true
	await _frames(2)
	player.sprint_input = false
	await _frames(40)
	_check(player.camera_rig.shoulder < 0.0, "Shift swaps to the left shoulder")
	await _shot("03_aim_left")
	player.sprint_input = true
	await _frames(2)
	player.sprint_input = false
	await _frames(40)
	_check(player.camera_rig.shoulder > 0.0, "Shift swaps back")

	# sniper: the wheel zooms instead of switching
	st.set_weapon("sniper")
	await _frames(30)
	player.camera_rig.pitch_node.rotation.x = deg_to_rad(-1.0)     # look down the street
	var fov0 := player.camera_rig.camera.fov
	for i in 4:
		player.switch_input = 1
		await _frames(3)
	await _frames(40)
	var fov1 := player.camera_rig.camera.fov
	_check(st.weapon == "sniper", "the wheel doesn't switch weapons while aiming the sniper")
	_check(fov1 < fov0 * 0.4, "sniper zoomed in (fov %.1f -> %.1f)" % [fov0, fov1])
	_check(not player.model.visible, "the player is hidden while zoomed in")
	await _shot("04_sniper_zoom")
	player.lock_input = false
	await _frames(40)
	_check(player.camera_rig.zoom_fov == 0.0, "zoom resets when aiming stops")
	_check(player.model.visible, "the player shows again")

	# Tab: only toggles the dev menu, also with a control focused
	var dm: DevMenu = main.find_children("*", "DevMenu", true, false)[0]
	_tab()
	await _idle(4)
	_check(dm.is_open(), "Tab opens the menu")
	var btn: Control = dm.find_children("*", "BaseButton", true, false)[0]
	btn.grab_focus()
	_check(root.get_viewport().gui_get_focus_owner() == btn, "a menu control has focus")
	await _idle(2)
	_tab()
	await _idle(4)
	_check(not dm.is_open(), "Tab closes the menu with a control focused")
	await _frames(2)

	# fists: LMB alone throws light punches (jab, cross), no lock-on needed
	st.set_weapon("fists")
	await _frames(10)
	var seen := []
	for i in 3:
		player.attack_input = true
		await _frames(2)
		player.attack_input = false
		seen.append(player.state == Player.State.PUNCH and not player.locked_on)
		await _frames(40)
	_check(seen == [true, true, true], "free light punches without lock-on " + str(seen))

	# speedometer
	var best: Vehicle = null
	for v: Vehicle in main.get("vehicles").get_children():
		if best == null or v.global_position.distance_to(player.global_position) < best.global_position.distance_to(player.global_position):
			best = v
	player.teleport(best.door_spot().origin + Vector3.UP * 0.3, 0.0)
	await _frames(20)
	player.use_input = true
	await _frames(2)
	player.use_input = false
	await _frames(150)
	player.move_input = Vector2(0, 1)
	await _frames(100)
	await _shot("05_speedometer")
	print("fails=", fails)
	quit(1 if fails > 0 else 0)


func _tab() -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = KEY_TAB
		e.physical_keycode = KEY_TAB
		e.pressed = down
		Input.parse_input_event(e)


func _check(ok: bool, what: String) -> void:
	print("[%s] %s" % ["ok" if ok else "FAIL", what])
	if not ok:
		fails += 1


## Input events are flushed per rendered frame, not per physics frame.
func _idle(n: int) -> void:
	for i in n:
		await process_frame


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png(out_dir.path_join(name + ".png"))
	print("[shot] ", name)
