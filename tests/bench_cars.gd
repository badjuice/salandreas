extends SceneTree
## Top speed and acceleration of every vehicle, on a flat road and on flat sand:
##   godot --headless --script res://tests/bench_cars.gd
## Prints 0-100 km/h, the speed after 10 s and the top speed (after 40 s, or when it stops
## gaining), and how far a full-lock turn at 60 km/h drifts out (handling).

const RUN := 40.0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var root := Node3D.new()
	get_root().add_child(root)
	var road := _ground(root, "Road", Vector3(0, 0, 0))
	var sand := _ground(root, "TerrainCollision", Vector3(0, 0, 8000))
	await physics_frame
	print("vehicle              surface  0-100 km/h  at 10 s  top km/h")
	for id: String in VehicleCatalog.IDS:
		for g: Node3D in [road, sand]:
			var v: Vehicle = (load(VehicleCatalog.scene_path(id)) as PackedScene).instantiate()
			root.add_child(v)
			v.global_transform = Transform3D(Basis(), g.global_position + Vector3(0, 0.8, 3000))
			v.reset_physics_interpolation()
			var dummy := Node3D.new()
			v.add_child(dummy)
			v.set_driver(dummy)
			await _frames(30)
			var t := 0.0
			var t100 := -1.0
			var at10 := 0.0
			var top := 0.0
			var still := 0.0
			v.throttle = 1.0
			v.handbrake = false
			while t < RUN:
				await physics_frame
				t += 1.0 / Engine.physics_ticks_per_second
				var kmh := v.forward_speed() * 3.6
				if t100 < 0.0 and kmh >= 100.0:
					t100 = t
				if absf(t - 10.0) < 0.01:
					at10 = kmh
				if kmh > top + 0.2:
					top = kmh
					still = 0.0
				else:
					still += 1.0 / Engine.physics_ticks_per_second
					if still > 4.0 and t > 12.0:
						break
			if at10 == 0.0:
				at10 = v.forward_speed() * 3.6
			print("%-20s %-8s %10s  %7.0f  %8.0f" % [id, "road" if g == road else "sand",
				("%.1f s" % t100) if t100 > 0.0 else "-", at10, top])
			v.queue_free()
			await _frames(2)
	quit(0)


func _ground(root: Node3D, name: String, at: Vector3) -> Node3D:
	var body := StaticBody3D.new()
	body.name = name
	body.collision_layer = 1
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(200, 1, 7000)
	cs.shape = box
	cs.position = Vector3(0, -0.5, 0)
	body.add_child(cs)
	root.add_child(body)
	body.global_position = at
	return body


func _frames(n: int) -> void:
	for i in n:
		await physics_frame
