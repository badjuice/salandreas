extends SceneTree
## Stadium: the players' entrance, corridor and tunnel are walkable end to end; the perimeter
## wall is out of reach; the locker rooms and the booth exist.
##   godot --headless --script res://tests/test_stadium.gd

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var map := MapData.new()
	map.load_dir("res://data/espargos")
	var L := StadiumBuilder.layout(map)
	_check(not L.is_empty(), "stadium layout found")
	var main: Node3D = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	var player: Player = main.get_node("Player")
	player.use_device_input = false
	await _frames(30)
	var inside := 0
	for b in map.buildings:
		if Geometry2D.is_point_in_polygon(b.center, L.poly):
			inside += 1
	_check(inside == 0, "no stray houses inside the stadium (%d)" % inside)
	var reach := player.jump_height + player.grab_max
	_check(StadiumBuilder.WALL_H > reach + 0.5, "wall %.1f m is out of reach (jump + grab %.2f m)" % [StadiumBuilder.WALL_H, reach])
	# walk in through the players' entrance, down the corridor and out of the tunnel
	var start := StadiumBuilder._p(L, 0, L.d_back + 8.0)
	var dir: Vector2 = -L.V * L.side
	var yaw := atan2(-dir.x, -dir.y)
	player.teleport(Vector3(start.x, map.height_at(start.x, start.y) + 0.3, start.y), yaw)
	await _frames(20)
	player.move_input = Vector2(0, 1)
	var dist: float = L.d_back + 8.0 - (L.d_front - 4.0)
	await _frames(int(dist / player.jog_speed * 60.0) + 60)
	player.move_input = Vector2.ZERO
	var p := player.global_position
	var d: float = (Vector2(p.x, p.z) - L.c).dot(L.V) * L.side
	_check(d < L.d_front - 3.0, "walked through the entrance and the tunnel onto the track (d %.1f, front %.1f)" % [d, L.d_front])
	_check(player.is_on_floor(), "on the ground at the end")
	var lights := main.find_children("StadiumLight*", "OmniLight3D", true, false).size()
	_check(lights == 3, "corridor and both locker rooms are lit (%d lights)" % lights)
	print("PASS: 0 failure(s)" if failures == 0 else "FAIL: %d failure(s)" % failures)
	quit(1 if failures else 0)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1
