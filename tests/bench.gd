extends SceneTree
## Rough GPU cost breakdown: average frame time with individual features switched off.
##   godot --script res://tests/bench.gd

const FRAMES := 40
var main: Node3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	main.get_node("Player").use_device_input = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await _frames(20)
	var env: Environment = main.get_node("WorldEnvironment").environment
	var sun: DirectionalLight3D = main.get_node("Sun")
	var world: Node3D = main.get_node("World")
	await _measure("baseline")
	main.get_node("HUD/Minimap").visible = false
	main.get_node("HUD/Minimap/SubViewport").render_target_update_mode = SubViewport.UPDATE_DISABLED
	await _measure("no minimap")
	env.ssao_enabled = false
	await _measure("+ no ssao")
	sun.shadow_enabled = false
	await _measure("+ no sun shadows")
	world.get_node("Vegetation").visible = false
	await _measure("+ no vegetation")
	world.get_node("Buildings").visible = false
	await _measure("+ no buildings")
	world.get_node("Roads").visible = false
	await _measure("+ no roads")
	world.get_node("Terrain").visible = false
	await _measure("+ no terrain")
	quit(0)


func _measure(label: String) -> void:
	await _frames(5)
	var t0 := Time.get_ticks_usec()
	await _frames(FRAMES)
	var ms := (Time.get_ticks_usec() - t0) / 1000.0 / FRAMES
	print("[bench] %-20s %7.1f ms/frame  (%.0f fps)" % [label, ms, 1000.0 / ms])


func _frames(n: int) -> void:
	for i in n:
		await process_frame
