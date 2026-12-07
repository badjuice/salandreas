extends SceneTree
## v0.14 (needs a display): traffic on the streets, people on the sidewalks, the crowd in the
## stand and at the port, a carjack, tyre smoke, sparks off a wall, a pedestrian run over.
##   godot --display-driver x11 --disable-vsync --resolution 1600x900 --script res://tests/capture_v14.gd -- <out_dir>

var out_dir := "user://v14"
var main: Node3D
var player: Player
var traffic: TrafficManager
var graph: RoadGraph
var map: MapData
var cam: Camera3D


func _initialize() -> void:
	TrafficManager.in_scripts = true
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run.call_deferred()


func _run() -> void:
	map = MapData.new()
	map.load_dir("res://data/espargos")
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	player = main.get_node("Player")
	player.use_device_input = false
	traffic = main.get("traffic")
	graph = main.get_node("World/RoadGraph")
	cam = Camera3D.new()
	cam.fov = 55.0
	main.add_child(cam)
	await _frames(700)

	# 1. a street with traffic and people: behind the busiest car
	var car := _car_with_company()
	if car:
		var f := -car.global_basis.z
		var c := car.global_position
		_look(c - f * 9.0 + Vector3.UP * 3.2, c + f * 12.0)
		for i in 20:
			await physics_frame
			_look(car.global_position - (-car.global_basis.z) * 9.0 + Vector3.UP * 3.2, car.global_position + (-car.global_basis.z) * 12.0)
		await _shot("01_traffic")
	# 2. people walking: close to one
	var walker: Pedestrian = null
	for p in traffic.peds:
		if is_instance_valid(p) and (p as Pedestrian).mode == Pedestrian.Mode.WALK:
			walker = p
			break
	if walker:
		for i in 10:
			await physics_frame
			var w := walker.global_position + Vector3.UP * 1.0
			var fw := -walker.model.global_basis.z
			_look(w + fw * 4.0 + walker.model.global_basis.x * 1.5 + Vector3.UP * 0.4, w)
		await _shot("02_pedestrian")
	# 3. the crowd in the stand
	var seated: Array = []
	for n in traffic.get_children():
		if n is Pedestrian and (n as Pedestrian).mode == Pedestrian.Mode.SIT:
			seated.append(n)
	if not seated.is_empty():
		var mid := Vector3.ZERO
		for p: Pedestrian in seated:
			mid += p.global_position
		mid /= seated.size()
		var face := -(seated[0] as Pedestrian).model.global_basis.z
		_look(mid + face * 22.0 + Vector3.UP * 4.0, mid)
		await _frames(5)
		await _shot("03_stand_crowd")
	# 4. the port: people on the quay
	var port: Dictionary = map.port
	if not port.is_empty():
		var q: Vector2 = port.quay_mid
		var N: Vector2 = port.normal
		var T: Vector2 = port.tangent
		var at := Vector3(q.x, float(port.height) + 1.0, q.y)
		_look(at + Vector3(N.x, 0, N.y) * 14.0 + Vector3(T.x, 0, T.y) * 8.0 + Vector3.UP * 4.0, at - Vector3(N.x, 0, N.y) * 4.0)
		await _frames(5)
		await _shot("04_port_people")

	# 5. carjack: the follow camera, three moments
	traffic.enabled = false
	car = _car_with_company()
	if car:
		cam.current = false
		var ai: TrafficDriver = car.ai
		ai.halted = true
		await _frames(90)
		var spot := car.door_spot(0).origin
		player.teleport(spot + (spot - car.global_position).normalized() * 1.5 + Vector3.UP * 0.3, 0.0)
		await _frames(15)
		var side := (spot - car.global_position).normalized()
		player.use_input = true
		await _frames(3)
		player.use_input = false
		var pulled := -1
		for f in 300:
			await physics_frame
			var c := car.global_position + Vector3.UP * 1.0
			_look(c + side * 6.0 + car.global_basis.z * 3.5 + Vector3.UP * 1.4, c + side * 1.2)
			if String(player._move.get("phase", "")) == "pull" and pulled < 0:
				pulled = f
			if pulled >= 0 and f == pulled + 6:
				await _shot("05a_carjack_pull")
			if pulled >= 0 and f == pulled + 30:
				await _shot("05b_carjack_thrown")
			if player.state == Player.State.DRIVE:
				break
		# 6. burnout: tyre smoke from a standstill
		cam.current = false
		player.move_input = Vector2(0, 1)
		for f in 40:
			await physics_frame
			var c := car.global_position
			_look(c + car.global_basis.z * 7.0 + car.global_basis.x * 4.0 + Vector3.UP * 1.6, c)
			if f == 30:
				await _shot("06_tyre_smoke")
		player.move_input = Vector2(0, -1)
		await _frames(90)
		player.move_input = Vector2.ZERO
		player.use_input = true
		await _frames(3)
		player.use_input = false
		await _frames(200)

	# 7. sparks: a car scraping along a wall at speed (on the stadium pitch)
	var L := StadiumBuilder.layout(map)
	var pc: Vector2 = L.c
	var flat := Vector3(pc.x, map.height_at(pc.x, pc.y), pc.y)
	player.teleport(flat + Vector3(20, 0.5, 20), 0.0)
	var wall := StaticBody3D.new()
	var ws := CollisionShape3D.new()
	var wb := BoxShape3D.new()
	wb.size = Vector3(0.5, 2.0, 60.0)
	ws.shape = wb
	wall.add_child(ws)
	var wm := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = wb.size
	wm.mesh = bm
	wall.add_child(wm)
	main.add_child(wall)
	wall.global_position = flat + Vector3(1.4, 1.0, 0)
	await _frames(5)
	var ram := _vehicle("nakato_hilo", flat + Vector3(-1.5, 0.6, 26.0), -0.22)
	await _frames(60)
	ram.set_driver(ram)
	ram.linear_velocity = Vector3(0.22, 0, -1).normalized() * 14.0
	var sparked := false
	for f in 120:
		ram.throttle = 0.8
		ram.steer_input = 0.25
		await physics_frame
		var c := ram.global_position
		_look(c + Vector3(-1.5, 3.2, -6.5), c + Vector3(1.1, 0.5, 0.5))
		if ram.get_node("Sparks").emitting and not sparked and ram.global_position.x - flat.x > -0.5:
			sparked = true
			for k in 3:
				ram.throttle = 0.8
				await physics_frame
			await _shot("07_sparks")
	ram.set_driver(null)
	ram.queue_free()
	wall.queue_free()

	# 8. run over: a pedestrian hit by a car
	var ped := Pedestrian.create(RandomNumberGenerator.new())
	traffic.add_child(ped)
	ped.global_position = flat + Vector3(-12, 0.2, -10.0)
	ped.mode = Pedestrian.Mode.STAND
	await _frames(20)
	var hit := _vehicle("nakato_dynamo", flat + Vector3(-12, 0.8, 8.0), 0.0)
	hit.set_driver(hit)
	hit.linear_velocity = Vector3(0, 0, -12.0)
	var down := -1
	for f in 160:
		hit.throttle = 0.4
		await physics_frame
		var c := ped.global_position + Vector3.UP * 0.8
		_look(c + Vector3(7.0, 2.0, 2.0), c)
		if ped.is_down() and down < 0:
			down = f
		if down >= 0 and f == down + 8:
			await _shot("08a_run_over")
		if down >= 0 and f == down + 60:
			hit.throttle = 0.0
			await _shot("08b_run_over_down")
	print("done")
	quit()


func _car_with_company() -> Vehicle:
	var best: Vehicle = null
	var best_n := -1
	for v in traffic.cars:
		if not is_instance_valid(v) or not (v as Vehicle).is_npc_driven():
			continue
		var n := 0
		for o in traffic.cars + traffic.peds:
			if is_instance_valid(o) and o != v and (o as Node3D).global_position.distance_to((v as Node3D).global_position) < 40.0:
				n += 1
		if n > best_n:
			best_n = n
			best = v
	return best


func _vehicle(id: String, at: Vector3, yaw: float) -> Vehicle:
	var v: Vehicle = (load(VehicleCatalog.scene_path(id)) as PackedScene).instantiate()
	v.add_to_group("vehicles", true)
	main.get("vehicles").add_child(v)
	v.global_transform = Transform3D(Basis(Vector3.UP, yaw), at)
	v.reset_physics_interpolation()
	return v


func _look(from: Vector3, at: Vector3) -> void:
	cam.current = true
	cam.look_at_from_position(from, at)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png(out_dir.path_join(name + ".png"))
	print("[shot] ", name)
