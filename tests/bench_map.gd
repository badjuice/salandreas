extends SceneTree
## Frame time of the big map: idle, dragging, and with parts switched off, to find what's slow.
##   godot --display-driver x11 --resolution 1600x900 --script res://tests/bench_map.gd


func _initialize() -> void:
	TrafficManager.in_scripts = true
	# a test window in the background only gets a frame a second with vsync on
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	_run.call_deferred()


func _ms(label: String, n: int, step: Callable) -> void:
	var t0 := Time.get_ticks_usec()
	for i in n:
		step.call(i)
		await process_frame
	print("BENCH %-34s %7.2f ms/frame" % [label, (Time.get_ticks_usec() - t0) / 1000.0 / n])


func _run() -> void:
	var main: Node3D = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	(main.get_node("Player") as Player).use_device_input = false
	for i in 90:
		await process_frame
	await _ms("game, map closed", 60, func(_i: int) -> void: pass)
	var big: BigMap = main.get_node("BigMap")
	big.show_map()
	for i in 10:
		await process_frame
	var drag := func(i: int) -> void:
		var ev := InputEventMouseMotion.new()
		ev.relative = Vector2(12, 5) * (1.0 if (i / 30) % 2 == 0 else -1.0)
		big._dragging = true
		big._on_gui_input(ev)
	for sz in [500.0, 2000.0, 6500.0]:
		big._size = sz
		big._update_camera()
		await _ms("idle %d m" % sz, 30, func(_i: int) -> void: pass)
		await _ms("drag %d m" % sz, 60, drag)
	big._size = 2000.0
	big._update_camera()
	for id in BigMap.shown:
		big._set_shown(id, false)
	await _ms("drag 2000 m, layers off", 60, drag)
	big._viewport.msaa_3d = Viewport.MSAA_DISABLED
	await _ms("drag 2000 m, layers off, no msaa", 60, drag)
	big._viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var vp := big._viewport
	big._viewport = SubViewport.new()     # a dummy, so the drag doesn't re-enable the real one
	await _ms("drag, no 3d map render", 60, drag)
	for id in BigMap.shown:
		big._set_shown(id, true)
	await _ms("drag, layers on, no 3d map", 60, drag)
	big._viewport = vp
	quit()
