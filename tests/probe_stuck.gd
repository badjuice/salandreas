extends SceneTree
## Slams every vehicle into the ground in a few ways (flat drop, nose-dive, roll at speed, onto the
## roof) on flat ground and on a slope, and reports how deep any corner of the body ends up under
## the terrain, and whether it can still move. A car "stuck in the floor" shows as a corner
## below the surface after it settles.
##   godot --display-driver x11 --script res://tests/probe_stuck.gd      (ONLY=<vehicle id>)

var main: Node3D
var player: Player
var map: MapData
var bad := 0


func _initialize() -> void:
	TrafficManager.in_scripts = true
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	player = main.get_node("Player")
	player.use_device_input = false
	player.stats.god_mode = true
	map = MapData.new()
	map.load_dir("res://data/espargos")
	await _frames(60)
	var only := OS.get_environment("ONLY")
	var spots := {"flat": _find_spot(0.0, 4.0), "slope": _find_spot(14.0, 26.0)}
	for spot_name: String in spots:
		var at: Vector3 = spots[spot_name]
		print("spot %s at %s" % [spot_name, at])
		player.teleport(at + Vector3(0, 2, 30), 0.0)
		await _frames(20)
		for id: String in VehicleCatalog.IDS:
			if only != "" and id != only:
				continue
			for sc: String in ["drop 12 m", "nose-dive 25 m/s", "roll 25 m/s", "roof 20 m/s", "side slam 30 m/s"]:
				await _case(id, sc, at, spot_name)
	print("== %d stuck" % bad)
	quit(1 if bad else 0)


func _case(id: String, sc: String, at: Vector3, spot_name: String) -> void:
	var v: Vehicle = (load(VehicleCatalog.scene_path(id)) as PackedScene).instantiate()
	v.add_to_group("vehicles", true)
	main.get("vehicles").add_child(v)
	var b := Basis.IDENTITY
	var p := at + Vector3.UP * 3.0
	var vel := Vector3.ZERO
	var ang := Vector3.ZERO
	match sc:
		"drop 12 m":
			p = at + Vector3.UP * 12.0
		"nose-dive 25 m/s":
			b = Basis(Vector3.RIGHT, -0.9)
			p = at + Vector3.UP * 4.0
			vel = Vector3(0, -18, -17)
		"roll 25 m/s":
			p = at + Vector3.UP * 1.5
			vel = Vector3(25, -4, 0)
			ang = Vector3(0, 0, -9)
		"roof 20 m/s":
			b = Basis(Vector3.FORWARD, PI)
			p = at + Vector3.UP * 5.0
			vel = Vector3(0, -20, 0)
		"side slam 30 m/s":
			b = Basis(Vector3.FORWARD, PI * 0.5)
			p = at + Vector3.UP * 4.0
			vel = Vector3(-10, -28, 0)
	v.global_transform = Transform3D(b, p)
	v.reset_physics_interpolation()
	await _frames(1)
	v.linear_velocity = vel
	v.angular_velocity = ang
	var worst := 0.0
	for f in 240:
		await physics_frame
		worst = maxf(worst, _depth(v))
	var end_depth := _depth(v)
	# can it get out? push it along the ground for a moment
	var p0 := v.global_position
	for f in 60:
		await physics_frame
		v.apply_central_force(Vector3(1, 0, 0) * v.mass * 8.0)
	var moved := v.global_position.distance_to(p0)
	var stuck := end_depth > 0.3
	if stuck:
		bad += 1
	print("  %-15s %-6s %-18s deepest %.2f m, after settling %.2f m under, pushed %.1f m%s" % [
		id, spot_name, sc, worst, end_depth, moved, "   STUCK" if stuck else ""])
	v.queue_free()
	await _frames(2)


## How far the deepest corner of the body's collision boxes is under the terrain (0 if none is).
func _depth(v: Vehicle) -> float:
	var deepest := 0.0
	for c in v.get_children():
		var cs := c as CollisionShape3D
		if cs == null or not (cs.shape is BoxShape3D):
			continue
		var h: Vector3 = (cs.shape as BoxShape3D).size * 0.5
		for sx: float in [-1.0, 1.0]:
			for sy: float in [-1.0, 1.0]:
				for sz: float in [-1.0, 1.0]:
					var w := cs.global_transform * Vector3(sx * h.x, sy * h.y, sz * h.z)
					deepest = maxf(deepest, map.height_at(w.x, w.z) - w.y)
	return deepest


## Open land (no roads or buildings within 15 m) with a slope in [lo, hi] degrees, near the start.
func _find_spot(lo: float, hi: float) -> Vector3:
	var c := player.global_position
	for r in range(20, 900, 10):
		for k in 24:
			var q := Vector2(c.x, c.z) + Vector2.from_angle(TAU * k / 24.0) * float(r)
			if map.road_clearance(q, true) < 15.0 or map.inside_building(q, 15.0):
				continue
			var h := map.height_at(q.x, q.y)
			if h < map.sea_level + 3.0:
				continue
			var gx := map.height_at(q.x + 2.0, q.y) - map.height_at(q.x - 2.0, q.y)
			var gz := map.height_at(q.x, q.y + 2.0) - map.height_at(q.x, q.y - 2.0)
			var deg := rad_to_deg(atan(Vector2(gx, gz).length() / 4.0))
			if deg >= lo and deg <= hi:
				return Vector3(q.x, h, q.y)
	return c


func _frames(n: int) -> void:
	for i in n:
		await physics_frame
