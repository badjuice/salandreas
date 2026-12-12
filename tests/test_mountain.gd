extends SceneTree
## Morro Curral should be hard to climb straight up its sides (cliff bands), while the road to
## the radio mast stays drivable/walkable.
##   godot --headless --script res://tests/test_mountain.gd
## Exits with code 0 when all checks pass, 1 otherwise.

const TRIES := 8

var failures := 0
var player: Player
var map: MapData


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	map = MapData.new()
	map.load_dir("res://data/espargos")
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	player = main.get_node("Player")
	player.use_device_input = false
	await _frames(30)
	var peak := Vector2.ZERO
	# Morro Curral (the map now holds other OSM hills too, like Morrinho do Carvão)
	for pl in map.places:
		if pl.type in ["peak", "volcano"] and (peak == Vector2.ZERO or pl.name == "Morro Curral"):
			peak = pl.pos
	var top := map.height_at(peak.x, peak.y)
	# straight up from 8 directions, starting on the flank 34 m below the top (heights count
	# from the map's lowest ground, which moves when the map grows)
	var blocked := 0
	for k in TRIES:
		var dir := Vector2.from_angle(TAU * k / TRIES)
		var start := peak + dir * 40.0
		var r := 40.0
		while r < 400.0 and map.height_at(start.x, start.y) > top - 34.0:
			r += 4.0
			start = peak + dir * r
		player.teleport(Vector3(start.x, map.height_at(start.x, start.y) + 0.5, start.y), 0.0)
		await _frames(20)
		var y0 := player.global_position.y
		await _walk(-dir, 25.0)
		var gained := player.global_position.y - y0
		var stopped := player.global_position.y < top - 12.0
		print("    from %3d°: climbed %.1f m, ended at %.1f m (top %.1f)%s" % [
			roundi(rad_to_deg(dir.angle())), gained, player.global_position.y, top, "  BLOCKED" if stopped else ""])
		if stopped:
			blocked += 1
	_check(blocked >= TRIES / 2, "walking straight up the flanks is blocked from most sides (%d of %d)" % [blocked, TRIES])
	_check(blocked < TRIES, "but there are scramble routes (%d of %d sides open)" % [TRIES - blocked, TRIES])

	print("PASS: 0 failure(s)" if failures == 0 else "FAIL: %d failure(s)" % failures)
	quit(1 if failures else 0)


## Sprint along a world direction for `seconds`, jumping now and then like a player would.
func _walk(dir: Vector2, seconds: float) -> void:
	var b := player.camera_rig.yaw_basis()
	var d := Vector3(dir.x, 0, dir.y).normalized()
	player.move_input = Vector2(d.dot(b.x), d.dot(-b.z))
	player.sprint_input = true
	for i in int(seconds * 2):
		player.jump_input = (i % 3 == 0)
		await _frames(30)
	player.jump_input = false
	player.move_input = Vector2.ZERO
	player.sprint_input = false
	await _frames(20)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1
