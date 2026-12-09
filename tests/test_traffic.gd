extends SceneTree
## Traffic and pedestrians (v0.14):
##   the road graph is baked and connected; people sit in the stand and stand on the quay
##   traffic cars spawn around the player, drive along the roads and keep to them
##   people walk the sidewalks
##   a car slows down and stops behind the player standing in its lane
##   a car at speed knocks a pedestrian down (ragdoll); a slow one only nudges
##   the player hit at moderate speed is hurt; at walking pace not
##   carjacking: F at a traffic car stops it, the driver is pulled out, the player drives
##   getting in from the passenger side: slides across to the wheel
##   tyre smoke on a hard launch
##   godot --headless --script res://tests/test_traffic.gd

var failures := 0
var main: Node3D
var player: Player
var traffic: TrafficManager
var graph: RoadGraph


func _initialize() -> void:
	TrafficManager.in_scripts = true
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	player = main.get_node("Player")
	player.use_device_input = false
	traffic = main.get("traffic")
	graph = main.get_node("World/RoadGraph") as RoadGraph
	await _frames(10)

	# --- the graph --------------------------------------------------------------------------
	_check(graph != null and graph.road_count() > 100, "road graph baked (%d roads)" % (graph.road_count() if graph else 0))
	var joined := 0
	var drivable := 0
	for r in graph.road_count():
		if graph.is_drivable(r):
			drivable += 1
			if not graph.continuations(r, 1).is_empty() or not graph.continuations(r, -1).is_empty():
				joined += 1
	_check(joined > drivable * 0.8, "drivable roads join others (%d of %d)" % [joined, drivable])
	var sitting := 0
	var standing := 0
	for p: Pedestrian in traffic.get_children().filter(func(n: Node) -> bool: return n is Pedestrian):
		if p.mode == Pedestrian.Mode.SIT:
			sitting += 1
		elif p.mode in [Pedestrian.Mode.STAND, Pedestrian.Mode.TALK]:
			standing += 1
	_check(sitting >= 10, "spectators in the stand (%d)" % sitting)
	_check(standing >= 4, "people standing at the port (%d)" % standing)

	# --- spawning and driving ---------------------------------------------------------------
	await _frames(600)
	var driving := traffic.cars.filter(func(v: Vehicle) -> bool: return is_instance_valid(v) and v.is_npc_driven())
	_check(driving.size() >= 4, "traffic cars spawned (%d)" % driving.size())
	var walkers := []
	for p in traffic.peds:
		if is_instance_valid(p) and (p as Pedestrian).mode == Pedestrian.Mode.WALK:
			walkers.append(p)
	_check(walkers.size() >= 6, "pedestrians walking (%d)" % walkers.size())
	var moving := 0
	var on_road := 0
	var upright := 0
	for v: Vehicle in driving:
		if v.speed() > 3.0:
			moving += 1
		var ai0: TrafficDriver = v.ai
		var lp := graph.lane_point(ai0.road, ai0.s, ai0.dir, ai0.lane)
		var off := Vector2(lp.x - v.global_position.x, lp.z - v.global_position.z).length()
		# or on another road's surface (crossing a junction)
		var nr := graph.nearest(v.global_position, 40.0, true)
		if int(nr[0]) >= 0:
			var sp := graph.sample(nr[0], graph.project(nr[0], v.global_position))
			var on: Vector3 = sp[0]
			var surf := Vector2(on.x - v.global_position.x, on.z - v.global_position.z).length()
			if surf < graph.widths[int(nr[0])] * 0.5 + 1.5:
				off = 0.0
			else:
				print("    surface: %.1f m from road %d (width %.1f), steer %.2f" % [surf, nr[0], graph.widths[int(nr[0])], v.steer_input])
		if off < 3.0 or ai0.turning_round > 0.0:
			on_road += 1
		else:
			print("    off lane: %.1f m, road %d kind %d s %.0f/%.0f speed %.1f" % [off, ai0.road, graph.kinds[ai0.road], ai0.s, graph.length(ai0.road), v.speed()])
		if v.global_basis.y.y > 0.9:
			upright += 1
	_check(moving >= driving.size() * 0.6, "traffic is moving (%d of %d over 3 m/s)" % [moving, driving.size()])
	_check(on_road >= driving.size() - 1, "traffic keeps to the roads (%d of %d)" % [on_road, driving.size()])
	_check(upright == driving.size(), "traffic upright (%d of %d)" % [upright, driving.size()])
	var walk_ok := 0
	for p: Pedestrian in walkers:
		var wp := p._walk_point(0.0)
		if Vector2(wp.x - p.global_position.x, wp.z - p.global_position.z).length() < 2.5:
			walk_ok += 1
		else:
			# or on a street (road or sidewalk), crossing at a junction
			var pr := graph.nearest(p.global_position, 20.0, true)
			if int(pr[0]) >= 0:
				var at: Vector3 = graph.sample(pr[0], graph.project(pr[0], p.global_position))[0]
				var half := graph.widths[int(pr[0])] * 0.5 + graph.sidewalks[int(pr[0])] + 0.5
				if Vector2(at.x - p.global_position.x, at.z - p.global_position.z).length() < half:
					walk_ok += 1
	_check(walk_ok >= walkers.size() - 1, "pedestrians keep to the streets (%d of %d)" % [walk_ok, walkers.size()])

	# --- stops behind the player -----------------------------------------------------------
	traffic.enabled = false
	var car: Vehicle = _fastest(driving, graph)
	var ai: TrafficDriver = car.ai
	var fwd := -car.global_basis.z
	var ahead := graph.lane_point(ai.road, ai.s + 30.0 * ai.dir, ai.dir, ai.lane)
	player.teleport(ahead + Vector3.UP * 0.5, 0.0)
	var closest := INF
	var stopped := false
	for f in 500:
		await physics_frame
		var d := car.global_position.distance_to(player.global_position)
		closest = minf(closest, d)
		if car.speed() < 0.3 and d < 14.0:
			stopped = true
			break
	_check(stopped, "car stopped behind the player (closest %.1f m, speed %.1f)" % [closest, car.speed()])
	_check(player.stats.health >= 99.0, "not hit (health %.0f)" % player.stats.health)
	_check(fwd.length() > 0.0, "")

	# --- carjack -----------------------------------------------------------------------------
	var driver: Pedestrian = car.driver
	var spot := car.door_spot(0).origin
	player.teleport(spot + (spot - car.global_position).normalized() * 1.0 + Vector3.UP * 0.3, 0.0)
	await _frames(20)
	var jacked := [null]
	player.carjacked.connect(func(_v: Vehicle, who: Node) -> void: jacked[0] = who, CONNECT_ONE_SHOT)
	await _press_use()
	for f in 400:
		await physics_frame
		if player.state == Player.State.DRIVE:
			break
	_check(jacked[0] == driver, "the driver was pulled out")
	_check(player.state == Player.State.DRIVE and car.driver == player, "the player drives the stolen car (%s)" % Player.State.keys()[player.state])
	_check(is_instance_valid(driver) and driver.is_down(), "the old driver is down (%s)" % (Pedestrian.Mode.keys()[driver.mode] if is_instance_valid(driver) else "freed"))
	_check(car.ai == null, "no AI on the stolen car")

	# --- tyre smoke on a hard launch ---------------------------------------------------------
	var smoke := false
	player.move_input = Vector2(0, 1)
	for f in 90:
		await physics_frame
		for c in car.get_children():
			if c is CPUParticles3D and c.name.begins_with("Smoke") and (c as CPUParticles3D).emitting:
				smoke = true
	player.move_input = Vector2(0, -1)
	await _frames(120)
	player.move_input = Vector2.ZERO
	_check(smoke, "tyre smoke on a full-throttle launch")
	await _press_use()
	for f in 300:
		await physics_frame
		if player.state == Player.State.GROUND:
			break
	_check(player.state == Player.State.GROUND, "out again")

	# --- run over: a pedestrian -----------------------------------------------------------------
	var flat := _flat_spot()
	var ped := Pedestrian.create(RandomNumberGenerator.new())
	traffic.add_child(ped)
	ped.global_position = flat + Vector3(0, 0.2, -12.0)
	ped.mode = Pedestrian.Mode.STAND
	await _frames(20)
	var ram := _parked(flat + Vector3(0, 0.6, 6.0))
	ram.set_driver(ram)          # anything not null so the engine runs; driven by the test
	ram.linear_velocity = Vector3(0, 0, -11.0)
	for f in 120:
		ram.throttle = 0.6
		await physics_frame
		if ped.is_down():
			break
	_check(ped.is_down(), "a car at speed knocks a pedestrian down")
	_check(ped.health < Pedestrian.MAX_HEALTH, "the pedestrian is hurt (%.0f)" % ped.health)
	ram.throttle = 0.0
	ram.set_driver(null)
	ram.queue_free()

	# --- run over: the player --------------------------------------------------------------
	player.stats.set_health(100.0)
	player.teleport(flat + Vector3(8.0, 0.3, -12.0), 0.0)
	await _frames(30)
	var slow := _parked(flat + Vector3(8.0, 0.6, -6.0))
	slow.linear_velocity = Vector3(0, 0, -2.0)
	await _frames(90)
	_check(player.stats.health >= 99.0, "a car at walking pace only nudges (health %.0f)" % player.stats.health)
	slow.queue_free()
	await _frames(30)
	player.teleport(flat + Vector3(8.0, 0.3, -12.0), 0.0)
	await _frames(30)
	var fast := _parked(flat + Vector3(8.0, 0.6, 4.0))
	fast.set_driver(fast)
	fast.linear_velocity = Vector3(0, 0, -12.0)
	var downed := false
	for f in 150:
		fast.throttle = 0.5
		await physics_frame
		downed = downed or player.state == Player.State.RAGDOLL
	_check(player.stats.health < 90.0, "hit at speed hurts (health %.0f)" % player.stats.health)
	_check(downed, "and knocks the player down")
	fast.set_driver(null)
	fast.queue_free()
	await _frames(400)

	# --- passenger side --------------------------------------------------------------------------
	var hilo := _parked(flat + Vector3(-10.0, 0.6, 0.0), "nakato_hilo")
	await _frames(90)
	var ps := hilo.door_spot(1).origin
	player.teleport(ps + (ps - hilo.global_position).normalized() * 1.2 + Vector3.UP * 0.3, 0.0)
	await _frames(30)
	var opened := 0.0
	await _press_use()
	for f in 400:
		await physics_frame
		opened = maxf(opened, hilo.door_r)
		if player.state == Player.State.DRIVE:
			break
	_check(opened > 0.9, "the passenger door opened (%.2f)" % opened)
	_check(player.state == Player.State.DRIVE and player.get_parent() == hilo.seat(), "slid across to the wheel")
	_check(hilo.door_r < 0.01, "passenger door shut")

	print("%s: %d failure(s)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)


## The fastest car with 45 m of its road still ahead (the player is put 30 m in front of it;
## near a road's end that spot would be clamped to the junction, right under its nose).
func _fastest(list: Array, graph: RoadGraph) -> Vehicle:
	var best: Vehicle = null
	for v: Vehicle in list:
		var ai: TrafficDriver = v.ai
		var left := graph.length(ai.road) - ai.s if ai.dir > 0 else ai.s
		if left < 45.0:
			continue
		if best == null or v.speed() > best.speed():
			best = v
	return best if best else list[0]


## Middle of the stadium pitch: flat and open.
func _flat_spot() -> Vector3:
	var map := MapData.new()
	map.load_dir("res://data/espargos")
	for a in map.areas:
		if a.kind == "pitch" and String(a.get("name", "")).length() >= 0:
			var L := StadiumBuilder.layout(map)
			if not L.is_empty():
				var c: Vector2 = L.c
				return Vector3(c.x, map.height_at(c.x, c.y), c.y)
	return player.global_position


func _parked(at: Vector3, id := "nakato_dynamo") -> Vehicle:
	var v: Vehicle = (load(VehicleCatalog.scene_path(id)) as PackedScene).instantiate()
	v.add_to_group("vehicles", true)
	main.get("vehicles").add_child(v)
	v.global_transform = Transform3D(Basis(), at)
	v.reset_physics_interpolation()
	return v


func _press_use() -> void:
	player.use_input = true
	await _frames(3)
	player.use_input = false


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _check(ok: bool, what: String) -> void:
	if what == "":
		return
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1
