extends SceneTree
## Vehicles in the real world:
##   spawns: 12, two of each model, parked clear of buildings, settled on their wheels
##   F walks to the door, opens it, gets in, shuts it; the HUD name; driving; exit at rest
##   bailing out at speed hurts and ends on foot; the empty vehicle rolls on
##   every model drives on the road and turns; the bike and quad stay upright
##   off-road: the aluguer bogs down on sand, the Duna Cruiser doesn't
##   in the sea: the engine dies, the driver's O2 then health drain
##   godot --headless --script res://tests/test_vehicles.gd

var failures := 0
var main: Node3D
var player: Player
var map: MapData


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	map = MapData.new()
	map.load_dir("res://data/espargos")
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	player = main.get_node("Player")
	player.use_device_input = false
	await _frames(30)
	var vehicles: Array = main.get("vehicles").get_children()
	_check(vehicles.size() >= 20, "20+ vehicles spawned (%d)" % vehicles.size())
	var count := {}
	var bad := 0
	for v: Vehicle in vehicles:
		count[v.model_id] = count.get(v.model_id, 0) + 1
		var p := Vector2(v.global_position.x, v.global_position.z)
		if map.inside_building(p, 0.5):
			bad += 1
	_check(count.size() == 6 and count.values().min() >= 2, "two or more of each model %s" % count)
	var out_there := 0
	for v: Vehicle in vehicles:
		if map.road_clearance(Vector2(v.global_position.x, v.global_position.z)) > 40.0:
			out_there += 1
	_check(out_there >= 4, "vehicles out in the barren lands (%d)" % out_there)
	_check(bad == 0, "no vehicle inside a building (%d)" % bad)
	# settle: visit each one
	var unsettled := []
	for v: Vehicle in vehicles:
		player.teleport(v.global_position + Vector3(0, 0, 12), 0.0)
		await _frames(90)
		if v.global_basis.y.y < 0.95 or v.linear_velocity.length() > 0.3 or v.grounded_wheels < (2 if v.is_bike() else 4):
			unsettled.append("%s up %.2f v %.2f wheels %d" % [v.model_id, v.global_basis.y.y, v.linear_velocity.length(), v.grounded_wheels])
	_check(unsettled.is_empty(), "all parked vehicles rest on their wheels %s" % [unsettled])

	# --- the aluguer next to the start: enter, drive, exit -------------------------------
	var car := _nearest("nakato_aluguer")
	var spot := car.door_spot().origin
	player.teleport(spot + (spot - car.global_position).normalized() * 2.0 + Vector3.UP * 0.3, 0.0)
	await _frames(30)
	var named := [""]
	player.vehicle_entered.connect(func(v: Vehicle) -> void: named[0] = v.title(), CONNECT_ONE_SHOT)
	await _press_use()
	var opened := 0.0
	for f in 300:
		await physics_frame
		opened = maxf(opened, car.door)
		if player.state == Player.State.DRIVE:
			break
	_check(player.state == Player.State.DRIVE, "F: walked to the door, got in (state %s)" % Player.State.keys()[player.state])
	_check(opened > 0.9 and car.door < 0.01, "door opened (%.2f) and shut again (%.2f)" % [opened, car.door])
	_check(player.get_parent() == car.seat(), "player sits in the seat")
	_check(named[0] == "Nakato Aluguer", "vehicle name for the HUD: %s" % named[0])
	_check(car.driver == player, "vehicle has its driver")
	# drive on the stadium pitch: flat, open, the same for every model
	_on_pitch(car, 0.0)
	await _frames(30)
	var p0 := car.global_position
	var yaw0 := car.global_rotation.y
	player.move_input = Vector2(0, 1)
	await _frames(240)
	var dist := car.global_position.distance_to(p0)
	_check(dist > 25.0, "drove %.1f m in 4 s" % dist)
	player.move_input = Vector2(1, 0.6)
	await _frames(90)
	_check(absf(wrapf(car.global_rotation.y - yaw0, -PI, PI)) > 0.4, "steering turns it")
	player.move_input = Vector2(0, -1)
	for f in 400:
		await physics_frame
		if car.speed() < 0.5:
			break
	player.move_input = Vector2.ZERO
	await _frames(20)
	await _press_use()
	for f in 300:
		await physics_frame
		if player.state == Player.State.GROUND:
			break
	_check(player.state == Player.State.GROUND, "F at a stop: got out, on foot (state %s)" % Player.State.keys()[player.state])
	_check(player.get_parent() == main and car.driver == null and car.door < 0.01, "back in the world, door shut")
	_check(player.global_position.distance_to(car.global_position) < 3.5, "standing next to it")

	# --- bail out at speed ----------------------------------------------------------------
	await _press_use()
	for f in 300:
		await physics_frame
		if player.state == Player.State.DRIVE:
			break
	_on_pitch(car, 0.0)
	await _frames(30)
	player.move_input = Vector2(0, 1)
	for f in 600:
		await physics_frame
		if car.speed() > 16.0:
			break
	var hp := player.stats.health
	await _press_use()
	_check(player.state == Player.State.BAIL, "F at %.0f km/h: jumped out" % (car.speed() * 3.6))
	_check(player.stats.health < hp - 2.0 and player.stats.health > hp - player.bail_damage_max - 0.5,
		"bailing hurts a little (%.0f -> %.0f)" % [hp, player.stats.health])
	await _frames(20)
	_check(car.speed() > 8.0 and car.driver == null, "the empty vehicle rolls on (%.1f m/s)" % car.speed())
	for f in 300:
		await physics_frame
		if player.state == Player.State.GROUND:
			break
	_check(player.state == Player.State.GROUND, "got up after the tumble")
	player.stats.set_health(100)
	await _frames(120)
	_park(car)

	# --- every model drives --------------------------------------------------------------
	for id: String in VehicleCatalog.IDS:
		var v := _nearest(id)
		var res: Array = await _test_drive(v)
		_check(res[0] > 18.0 and res[1] > 0.8 and res[2] > 0.3, "%s: %.0f m in 4 s on the pitch, upright %.2f, turned %.2f rad" % [id, res[0], res[1], res[2]])

	# --- off-road: aluguer vs Duna Cruiser on the same sand --------------------------------
	var sand := _flat_sand()
	_check(sand != Vector3.INF, "found open sand")
	if sand != Vector3.INF:
		var slow: float = await _sand_run("nakato_aluguer", sand)
		var fast: float = await _sand_run("duna_cruiser", sand)
		_check(fast > slow * 1.25, "off-road: Duna Cruiser %.1f m/s vs aluguer %.1f m/s" % [fast, slow])

	# --- into the sea ---------------------------------------------------------------------
	var hilo := _nearest("nakato_hilo")
	await _enter(hilo)
	var sea := _deep_water(4.0)
	hilo.global_transform = Transform3D(Basis(), sea + Vector3.UP * 0.5)
	hilo.linear_velocity = Vector3.ZERO
	hilo.reset_physics_interpolation()
	await _frames(400)
	_check(hilo.engine_dead, "engine died in the sea")
	_check(player.head_underwater and player.needs_air_bar(), "driver under water: O2 bar")
	player.oxygen = 0.5
	var hp2 := player.stats.health
	await _frames(120)
	_check(player.stats.health < hp2 - 5.0, "out of air in the car: health drains (%.0f -> %.0f)" % [hp2, player.stats.health])
	player.move_input = Vector2(0, 1)
	var x0 := hilo.global_position
	await _frames(60)
	_check(hilo.global_position.distance_to(x0) < 2.0, "a drowned engine doesn't drive")
	player.move_input = Vector2.ZERO
	await _press_use()
	for f in 300:
		await physics_frame
		if player.state in [Player.State.SWIM, Player.State.DIVE, Player.State.GROUND]:
			break
	_check(player.state in [Player.State.SWIM, Player.State.DIVE], "got out into the water: swimming (%s)" % Player.State.keys()[player.state])

	print("PASS: 0 failure(s)" if failures == 0 else "FAIL: %d failure(s)" % failures)
	quit(1 if failures else 0)


func _nearest(id: String) -> Vehicle:
	var best: Vehicle = null
	for v: Vehicle in main.get("vehicles").get_children():
		if v.model_id == id and (best == null or v.global_position.distance_to(player.global_position) < best.global_position.distance_to(player.global_position)):
			best = v
	return best


func _press_use() -> void:
	player.use_input = true
	await _frames(2)
	player.use_input = false
	await _frames(1)


func _enter(v: Vehicle) -> void:
	var spot := v.door_spot().origin
	player.teleport(spot + Vector3.UP * 0.3, 0.0)
	await _frames(10)
	await _press_use()
	for f in 300:
		await physics_frame
		if player.state == Player.State.DRIVE:
			return


func _exit() -> void:
	player.move_input = Vector2.ZERO
	for f in 300:
		await physics_frame
		if player.vehicle == null or player.vehicle.speed() < 1.0:
			break
	await _press_use()
	for f in 400:
		await physics_frame
		if player.state in [Player.State.GROUND, Player.State.AIR, Player.State.SWIM]:
			break


## Drive 4 s straight on the pitch, then turn for 1.5 s: [metres, up.y, yaw change].
func _test_drive(v: Vehicle) -> Array:
	await _enter(v)
	_on_pitch(v, 12.0)
	await _frames(30)
	var p0 := v.global_position
	player.move_input = Vector2(0, 1)
	await _frames(240)
	var dist := v.global_position.distance_to(p0)
	var yaw0 := v.global_rotation.y
	player.move_input = Vector2(-1, 0.5)
	await _frames(90)
	var res := [dist, v.global_basis.y.y, absf(wrapf(v.global_rotation.y - yaw0, -PI, PI))]
	player.move_input = Vector2(0, -1)
	await _frames(120)
	await _exit()
	_park(v)
	return res


## Put the vehicle at one end of the stadium pitch, facing down its length (offset sideways
## from the goals by `side` metres).
func _on_pitch(v: Vehicle, side: float) -> void:
	var L := StadiumBuilder.layout(map)
	var u: Vector2 = L.U
	var c: Vector2 = L.c - u * (float(L.hl) - 8.0) + (L.V as Vector2) * side
	var fwd := Vector3(u.x, 0, u.y)
	var y := map.height_at(c.x, c.y)
	v.global_transform = Transform3D(Basis.looking_at(fwd, Vector3.UP), Vector3(c.x, y + 0.3, c.y))
	v.linear_velocity = Vector3.ZERO
	v.angular_velocity = Vector3.ZERO
	v.reset_physics_interpolation()


## Back to its parking spot (out of the way of the next test).
func _park(v: Vehicle) -> void:
	var mk: Marker3D = v.get_meta("spawn")
	v.global_transform = Transform3D(Basis(Vector3.UP, mk.global_rotation.y), mk.global_position + Vector3.UP * 0.1)
	v.linear_velocity = Vector3.ZERO
	v.angular_velocity = Vector3.ZERO
	v.reset_physics_interpolation()


func _flat_sand() -> Vector3:
	var info: LocationInfo = main.get_node("World/LocationInfo")
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for k in 20000:
		var c := map.origin + Vector2(rng.randf() * map.size.x, rng.randf() * map.size.y)
		if not map.contains(c, 60.0) or map.on_dev_island(c, 0.3) or info.paved(c):
			continue
		var y := map.height_at(c.x, c.y)
		if y < map.sea_level + 2.0:
			continue
		var ok := true
		# 60 m straight run east, flat, off-road, nothing in the way
		for s in range(0, 64, 4):
			var q := c + Vector2(s, 0)
			if info.paved(q) or map.normal_at(q.x, q.y).y < 0.985 or absf(map.height_at(q.x, q.y) - y) > 2.5 \
					or map.inside_building(q, 4.0) or map.road_clearance(q) < 3.0:
				ok = false
				break
		if ok:
			for t in map.trees:
				var tp: Vector3 = t.pos
				if Geometry2D.get_closest_point_to_segment(Vector2(tp.x, tp.z), c, c + Vector2(64, 0)).distance_to(Vector2(tp.x, tp.z)) < 4.0:
					ok = false
					break
		if ok:
			return Vector3(c.x, y, c.y)
	return Vector3.INF


## Average speed over 4 s of full throttle from a standstill on sand, heading east.
func _sand_run(id: String, at: Vector3) -> float:
	var v := _nearest(id)
	await _enter(v)
	v.global_transform = Transform3D(Basis(Vector3.UP, -PI * 0.5), at + Vector3.UP * 0.3)
	v.linear_velocity = Vector3.ZERO
	v.angular_velocity = Vector3.ZERO
	v.reset_physics_interpolation()
	await _frames(40)
	var p0 := v.global_position
	player.move_input = Vector2(0, 1)
	await _frames(240)
	var avg := v.global_position.distance_to(p0) / 4.0
	print("    %s on sand: offroad=%s avg %.1f m/s" % [id, v.offroad, avg])
	await _exit()
	_park(v)
	return avg


func _deep_water(depth: float) -> Vector3:
	for r in range(0, map.rows, 3):
		for c in range(0, map.cols, 3):
			var x := map.origin.x + c * map.step
			var z := map.origin.y + r * map.step
			var p := Vector2(x, z)
			if map.sea_level - map.h(c, r) > depth and map.contains(p, 30.0) and not map.near_bridge(p, 20.0) and not map.in_port(p, 20.0):
				return Vector3(x, map.sea_level, z)
	return Vector3.ZERO


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1
