extends SceneTree
## Handling numbers (prints, no pass/fail): 0-50 / 0-80 km/h and top speed of every vehicle on
## a flat road and a flat off-road plane (up in the sky, away from the world), and how far a
## parked car moves on a slope (SLOPE, default 15°). MODE=climb: full throttle up off-road ramps
## (DEGS, default 20,30). ONLY=<id> for one vehicle.
##   godot --display-driver x11 --script res://tests/probe_offroad.gd

var main: Node3D
var player: Player


func _initialize() -> void:
	TrafficManager.in_scripts = true
	_run.call_deferred()


func _plane(name: String, at: Vector3, tilt := 0.0) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.name = name
	b.collision_layer = 1
	var cs := CollisionShape3D.new()
	var bx := BoxShape3D.new()
	bx.size = Vector3(60, 2, 3000)
	cs.shape = bx
	b.add_child(cs)
	var holder := Node3D.new()        # its own parent: a second "TerrainCollision" sibling would be renamed
	main.add_child(holder)
	holder.add_child(b)
	b.global_transform = Transform3D(Basis(Vector3.RIGHT, tilt), at)
	return b


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	player = main.get_node("Player")
	player.use_device_input = false
	await _frames(120)
	player.stats.god_mode = true
	(main.get_node("Wanted") as Node).set_physics_process(false)
	var road := _plane("ProbeRoad", Vector3(9000, 700, 9000))
	var sand := _plane("TerrainCollision", Vector3(9200, 700, 9000))
	var hill := _plane("TerrainCollision", Vector3(9400, 700, 9000), deg_to_rad(float(OS.get_environment("SLOPE") if OS.get_environment("SLOPE") != "" else "15")))
	player.teleport(Vector3(9000, 702, 9000), 0.0)
	await _frames(10)
	var only := OS.get_environment("ONLY")
	if OS.get_environment("MODE") == "climb":
		var degs := [20.0, 30.0] if OS.get_environment("DEGS") == "" else Array(OS.get_environment("DEGS").split(",")).map(func(x): return float(x))
		for deg in degs:
			var ramp := _plane("TerrainCollision", Vector3(9800 + deg * 10.0, 700, 9000), deg_to_rad(deg))
			for id in VehicleCatalog.IDS:
				if only != "" and id != only:
					continue
				var v := main.call("spawn_vehicle_near_player", id) as Vehicle
				await _frames(5)
				var rb: Basis = ramp.global_basis
				# 300 m down the ramp from its middle (700 m up): further down, steep ramps reach
				# below sea level and the car would start under water (engine dead)
				v.global_transform = Transform3D(rb, ramp.global_position + rb.y * 1.6 + rb.z * 300.0)
				v.linear_velocity = Vector3.ZERO
				v.reset_physics_interpolation()
				v.set_driver(main)
				await _frames(40)
				var p0 := v.global_position
				v.throttle = 1.0
				var best := 0.0
				for f in 60 * 12:
					await physics_frame
					best = maxf(best, v.speed() * 3.6)
				var up_m := v.global_position.y - p0.y
				print("PROBE climb %2.0f° %-15s rose %5.1f m in 12 s, top %3.0f km/h, end %3.0f km/h" % [deg, id, up_m, best, v.speed() * 3.6])
				v.set_driver(null)
				v.queue_free()
				await _frames(3)
		quit()
		return
	for id in VehicleCatalog.IDS:
		if only != "" and id != only:
			continue
		var line := "%-15s" % id
		for surf in [[road, "road"], [sand, "off"]]:
			var v := main.call("spawn_vehicle_near_player", id) as Vehicle
			await _frames(5)
			var base: Vector3 = (surf[0] as Node3D).global_position
			v.global_transform = Transform3D(Basis(Vector3.UP, PI), base + Vector3(0, 1.6, -1400))
			v.linear_velocity = Vector3.ZERO
			v.reset_physics_interpolation()
			v.set_driver(main)
			await _frames(40)
			v.throttle = 1.0
			var t50 := -1.0
			var t80 := -1.0
			var t := 0.0
			var off := false
			for f in 60 * 25:
				await physics_frame
				t += 1.0 / 60.0
				var kmh := v.speed() * 3.6
				if t50 < 0 and kmh >= 50.0: t50 = t
				if t80 < 0 and kmh >= 80.0: t80 = t
				off = v.offroad
			line += "  %s(%s): 0-50 %4.1fs 0-80 %4.1fs top %3.0f km/h" % [surf[1], "o" if off else "r", t50, t80, v.speed() * 3.6]
			v.throttle = 0.0
			v.set_driver(null)
			v.queue_free()
			await _frames(3)
		# parked across the slope (the slope falls to the side)
		var p := main.call("spawn_vehicle_near_player", id) as Vehicle
		await _frames(5)
		var hb: Basis = (hill as Node3D).global_basis
		var top: Vector3 = hill.global_position + hb.y * 1.0
		p.global_transform = Transform3D(hb * Basis(Vector3.UP, PI * 0.5), top + hb.y * 0.6)
		p.linear_velocity = Vector3.ZERO
		p.reset_physics_interpolation()
		p.handbrake = true
		await _frames(60)
		var p0 := p.global_position
		await _frames(600)
		line += "  parked on slope: moved %.2f m in 10 s" % p.global_position.distance_to(p0)
		p.queue_free()
		print("PROBE ", line)
	quit()


func _frames(n: int) -> void:
	for i in n:
		await physics_frame
