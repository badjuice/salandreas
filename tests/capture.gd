extends SceneTree
## Renders screenshots from a few viewpoints for visual checks (needs a display, not headless).
##   godot --script res://tests/capture.gd -- <out_dir>
## Shots: spawn view, after running down the street, an overview from above, a sidewalk close-up.

var out_dir := "user://captures"


func _initialize() -> void:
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
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await _frames(60)
	await _shot("01_spawn")

	player.move_input = Vector2(0, 1)
	player.sprint_input = true
	await _frames(70)
	await _shot("02_sprinting")
	player.sprint_input = false
	player.move_input = Vector2.ZERO
	await _frames(30)

	player.camera_rig.rotate_by(Vector2(PI * 0.75, 0))
	await _frames(20)
	await _shot("03_turned")

	player.jump_input = true
	await _frames(12)
	await _shot("04_jump")
	player.jump_input = false
	await _frames(60)

	# high overview
	var cam := Camera3D.new()
	main.add_child(cam)
	cam.global_transform = Transform3D(Basis.from_euler(Vector3(-0.75, 0.5, 0)), player.global_position + Vector3(70, 90, 90))
	cam.cull_mask = 0xFFFFF & ~(1 << 19)
	cam.far = 3000
	cam.current = true
	await _frames(10)
	await _shot("05_overview")

	cam.global_transform = Transform3D(Basis.from_euler(Vector3(-0.35, 0.9, 0)), player.global_position + Vector3(9, 6, 6))
	await _frames(10)
	await _shot("06_street_close")

	# outskirts with wild vegetation, and a cluster of mapped trees (north-west of town)
	await _look(main, cam, Vector2(-330, 330), Vector2(-250, 250), 4.0, "07_outskirts")
	await _look(main, cam, Vector2(-290, -300), Vector2(-318, -330), 5.0, "08_trees")
	quit(0)


func _look(main: Node, cam: Camera3D, from: Vector2, to: Vector2, height: float, name: String) -> void:
	var a := Vector3(from.x, _ground(main, Vector3(from.x, 0, from.y)) + height, from.y)
	var b := Vector3(to.x, _ground(main, Vector3(to.x, 0, to.y)) + 1.0, to.y)
	cam.global_position = a
	cam.look_at(b)
	await _frames(10)
	await _shot(name)


func _ground(main: Node, p: Vector3) -> float:
	var space := (main as Node3D).get_world_3d().direct_space_state
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 300, p + Vector3.DOWN * 300, 1))
	return hit.position.y if hit else 0.0


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var path := out_dir.path_join(name + ".png")
	img.save_png(path)
	print("[capture] ", path)
