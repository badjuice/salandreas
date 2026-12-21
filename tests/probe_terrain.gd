extends SceneTree
## Every vehicle driven flat out over the real island's sand and rock (prints, no pass/fail):
##   godot --display-driver x11 --script res://tests/probe_terrain.gd
## SPOTS (default 6) unpaved starting points picked with a fixed seed; at each, 15 s full
## throttle with the wheel swinging side to side. Prints the average and top speed, the
## distance covered, and how often it ended up on its side or roof. ONLY=<id> for one vehicle.

var main: Node3D
var player: Player


func _initialize() -> void:
	TrafficManager.in_scripts = true
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	player = main.get_node("Player")
	player.use_device_input = false
	await _frames(120)
	player.stats.god_mode = true
	(main.get_node("Wanted") as Node).set_physics_process(false)
	var n_spots := int(OS.get_environment("SPOTS")) if OS.get_environment("SPOTS") != "" else 6
	var only := OS.get_environment("ONLY")
	var rng := RandomNumberGenerator.new()
	rng.seed = 2412
	var space := (main as Node3D).get_world_3d().direct_space_state
	var spots: Array[Vector3] = []
	var tries := 0
	while spots.size() < n_spots and tries < 20000:
		tries += 1
		var p := Vector3(rng.randf_range(-2200, 2200), 400, rng.randf_range(-3200, 3200))
		var h := space.intersect_ray(PhysicsRayQueryParameters3D.create(p, p + Vector3.DOWN * 800, 1))
		if h.is_empty() or (h.collider as Node).name != "TerrainCollision" or h.position.y < 3.0:
			continue
		if (h.normal as Vector3).y < 0.96 or (Vehicle.info and Vehicle.info.paved(Vector2(h.position.x, h.position.z))):
			continue
		var far := false
		for s in spots:
			far = far or s.distance_to(h.position) < 300.0
		if not far:
			spots.append(h.position)
	print("PROBE %d spots after %d tries" % [spots.size(), tries])
	for id in VehicleCatalog.IDS:
		if only != "" and id != only:
			continue
		var avg := 0.0
		var top := 0.0
		var dist := 0.0
		var flips := 0
		var offf := 0.0
		for si in spots.size():
			var s: Vector3 = spots[si]
			player.teleport(s + Vector3(0, 1.5, 12), 0.0)
			await _frames(20)
			var v := main.call("spawn_vehicle_near_player", id) as Vehicle
			await _frames(3)
			v.global_transform = Transform3D(Basis(Vector3.UP, rng.randf() * TAU), s + Vector3.UP * 1.4)
			v.linear_velocity = Vector3.ZERO
			v.reset_physics_interpolation()
			v.set_driver(main)
			v.handbrake = false
			await _frames(40)
			var p0 := v.global_position
			var sum := 0.0
			var flipped := false
			var ofc := 0
			v.throttle = 1.0
			for f in 60 * 15:
				await physics_frame
				v.steer_input = sin(f / 60.0 * 1.3) * 0.6
				sum += v.speed()
				top = maxf(top, v.speed() * 3.6)
				if v.global_basis.y.y < 0.3:
					flipped = true
				if v.offroad:
					ofc += 1
			avg += sum / (60 * 15)
			dist += v.global_position.distance_to(p0)
			offf += ofc / (60.0 * 15.0)
			flips += 1 if flipped else 0
			v.set_driver(null)
			v.queue_free()
			await _frames(3)
		var k := float(spots.size())
		print("PROBE %-15s avg %4.0f km/h  top %4.0f km/h  %5.0f m per run  off-road %3.0f%%  flipped %d/%d" % [id, avg / k * 3.6, top, dist / k, offf / k * 100.0, flips, spots.size()])
	quit()


func _frames(n: int) -> void:
	for i in n:
		await physics_frame
