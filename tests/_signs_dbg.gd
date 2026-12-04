extends SceneTree
func _initialize() -> void:
	_run.call_deferred()
func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	var main: Node3D = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	main.get_node("Player").use_device_input = false
	main.get_node("HUD").visible = false
	var cam := Camera3D.new()
	cam.cull_mask = 0xFFFFF & ~(1 << 19)
	main.add_child(cam)
	cam.current = true
	for i in 10: await process_frame
	var signs := main.find_children("Sign_*", "Label3D", true, false)
	print("signs ", signs.size())
	var picks := [0, 7, 15, 30, 45, 60]
	for k in picks:
		if k >= signs.size(): continue
		var l: Label3D = signs[k]
		var n := l.global_basis.z
		cam.global_position = l.global_position + n * 5.0 + Vector3(0, 0.3, 0)
		cam.look_at(l.global_position)
		for i in 8: await process_frame
		await RenderingServer.frame_post_draw
		root.get_viewport().get_texture().get_image().save_png(out + "/sign_%d.png" % k)
		print("sign ", k, " ", l.text)
	quit()
