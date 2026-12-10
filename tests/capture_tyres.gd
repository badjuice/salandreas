extends SceneTree
## A car pulling away hard (wheelspin: tyre smoke) and sliding, from low beside the wheels.
## godot --display-driver x11 --resolution 1280x720 --script res://tests/capture_tyres.gd -- <out dir>

var out_dir := "user://shots"


func _initialize() -> void:
	TrafficManager.in_scripts = true
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run.call_deferred()


func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	var player: Player = main.get_node("Player")
	player.use_device_input = false
	player.stats.god_mode = true
	for n in ["Help", "Stats"]:
		var ui := main.get_node("HUD").find_child(n, true, false) as CanvasItem
		if ui:
			ui.visible = false
	var spawn: Marker3D = main.get_node("World/PlayerSpawn")
	player.teleport(spawn.global_position + Vector3.UP * 0.2, spawn.global_rotation.y)
	for i in 30:
		await physics_frame
	var cam := Camera3D.new()
	cam.fov = 50.0
	main.add_child(cam)
	for id in ["duna_cruiser", "nakato_dynamo"]:
		var v := main.call("spawn_vehicle_near_player", id) as Vehicle
		v.global_transform = Transform3D(spawn.global_basis, spawn.global_position + Vector3.UP * 0.8 - spawn.global_basis.z * 6.0)
		v.reset_physics_interpolation()
		v.set_driver(main)
		for i in 40:
			await physics_frame
		if OS.get_environment("NOSHADOW") != "":
			for c in v.get_children():
				if c is CPUParticles3D:
					(c as CPUParticles3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		v.throttle = 1.0
		for i in 18:
			await physics_frame
		cam.current = true
		var p := v.global_position
		cam.look_at_from_position(p + v.global_basis.z * 7.0 + Vector3.UP * 7.0, p + v.global_basis.z * 1.5)
		await _shot("tyres_%s_from_above" % id)
		var side := v.global_basis.x
		cam.look_at_from_position(p + side * 4.5 + Vector3.UP * 0.9 + v.global_basis.z * 2.0, p + Vector3.DOWN * 0.3)
		await _shot("tyres_%s_launch" % id)
		for i in 50:
			await physics_frame
		v.steer_input = 1.0
		v.handbrake = true
		for i in 25:
			await physics_frame
		p = v.global_position
		cam.look_at_from_position(p + Vector3(5, 2.0, 5), p)
		await _shot("tyres_%s_slide" % id)
		v.throttle = 0.0
		v.steer_input = 0.0
		v.set_driver(null)
		v.queue_free()
		for i in 5:
			await physics_frame
	quit()


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png(out_dir.path_join(name + ".png"))
	print("[shot] ", name)
