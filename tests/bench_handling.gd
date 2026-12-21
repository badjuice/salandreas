extends SceneTree
## Cornering grip of every vehicle on a flat road and on flat sand:
##   godot --headless --script res://tests/bench_handling.gd
## Brings each one up to SPEED km/h (default 60), then holds full lock for 4 s with the
## throttle on: prints the steady lateral acceleration (g), how much speed it kept, yaw rate,
## and whether it rolled over. Then a 100-0 km/h stop (m).

func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var sp := float(OS.get_environment("SPEED")) if OS.get_environment("SPEED") != "" else 60.0
	var root := Node3D.new()
	get_root().add_child(root)
	var road := _ground(root, "Road", Vector3(0, 0, 0))
	var sand := _ground(root, "TerrainCollision", Vector3(0, 0, 20000))
	await physics_frame
	print("vehicle              surf   lat g  kept km/h  yaw deg/s  rolled  stop100 m")
	for id: String in VehicleCatalog.IDS:
		for g: Node3D in [road, sand]:
			var v: Vehicle = (load(VehicleCatalog.scene_path(id)) as PackedScene).instantiate()
			root.add_child(v)
			v.global_transform = Transform3D(Basis(), g.global_position + Vector3(0, 0.8, 0))
			v.reset_physics_interpolation()
			var dummy := Node3D.new()
			v.add_child(dummy)
			v.set_driver(dummy)
			await _frames(30)
			v.linear_velocity = -v.global_basis.z * sp / 3.6
			v.throttle = 0.6
			await _frames(30)
			v.steer_input = 1.0
			var lat := 0.0
			var yaw := 0.0
			var cnt := 0
			var rolled := false
			for f in 240:
				await physics_frame
				# hold speed roughly: throttle as needed
				v.throttle = 1.0 if v.forward_speed() * 3.6 < sp else 0.2
				if f > 120:
					var a := v.linear_velocity.length()
					yaw += absf(v.angular_velocity.y)
					lat += a * absf(v.angular_velocity.y)
					cnt += 1
				if v.global_basis.y.y < 0.3:
					rolled = true
			var kept := v.linear_velocity.length() * 3.6
			# braking
			v.steer_input = 0.0
			v.global_transform = Transform3D(Basis(), g.global_position + Vector3(60, 0.8, 0))
			v.angular_velocity = Vector3.ZERO
			v.linear_velocity = Vector3.ZERO
			v.reset_physics_interpolation()
			await _frames(30)
			v.linear_velocity = -v.global_basis.z * 100.0 / 3.6
			var p0 := v.global_position
			v.throttle = -1.0
			for f in 600:
				await physics_frame
				if v.forward_speed() < 0.5:
					break
			var stop := v.global_position.distance_to(p0)
			print("%-20s %-5s %6.2f  %9.0f  %9.0f  %6s  %8.1f" % [id, "road" if g == road else "sand",
				lat / maxf(cnt, 1) / 9.8, kept, rad_to_deg(yaw / maxf(cnt, 1)), "yes" if rolled else "no", stop])
			v.queue_free()
			await _frames(2)
	quit(0)


func _ground(root: Node3D, name: String, at: Vector3) -> Node3D:
	var body := StaticBody3D.new()
	body.name = name
	body.collision_layer = 1
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4000, 1, 4000)
	cs.shape = box
	cs.position = Vector3(0, -0.5, 0)
	body.add_child(cs)
	root.add_child(body)
	body.global_position = at
	return body


func _frames(n: int) -> void:
	for i in n:
		await physics_frame
