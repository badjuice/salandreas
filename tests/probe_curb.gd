extends SceneTree
## Every vehicle driven at a real raised sidewalk (the one beside the player spawn, a major road)
## from a standstill 4 m away (DIST=<m>: closer, e.g. 0.6 to nudge up from right at the kerb):
## straight at it and at shallow angles, gently (40% throttle) and flat out. Prints whether it got up onto the sidewalk and how fast it was going there.
##   godot --display-driver x11 --script res://tests/probe_curb.gd      (ONLY=<id>: one vehicle)

const ANGLES := [90.0, 45.0, 25.0]      # between the car's heading and the curb line
const THROTTLES := [0.4, 1.0]


func _initialize() -> void:
	TrafficManager.in_scripts = false      # empty streets: traffic would drive into the runs
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _on_sidewalk(space: PhysicsDirectSpaceState3D, p: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 2.0, p + Vector3.DOWN * 3.0)
	q.collision_mask = 1
	var r := space.intersect_ray(q)
	return not r.is_empty() and r.collider and String(r.collider.name) == "SidewalkCollision"


func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	var player: Player = main.get_node("Player")
	player.use_device_input = false
	player.stats.god_mode = true
	(main.get_node("Wanted") as Node).set_physics_process(false)
	var space := root.get_world_3d().direct_space_state
	await _frames(30)
	var map := MapData.new()
	map.load_dir("res://data/espargos")
	# a long straight stretch of real sidewalk with open ground behind it (no wall, no junction):
	# 30 m of it, and room to drive on for the shallow approaches
	var c0 := Vector3.ZERO
	var road_fwd := Vector3.ZERO
	var side := Vector3.ZERO
	var kerb := 0.0
	var found := false
	for road in map.roads:
		if found:
			break
		if not road.get("sidewalk", false) or road.points.size() < 2:
			continue
		var pts: PackedVector3Array = road.points
		for k in range(0, pts.size() - 1):
			var a3: Vector3 = pts[k]
			var b3: Vector3 = pts[k + 1]
			if Vector2(a3.x, a3.z).distance_to(Vector2(b3.x, b3.z)) < 40.0:
				continue
			var mid := (a3 + b3) * 0.5
			var f := Vector3(b3.x - a3.x, 0, b3.z - a3.z).normalized()
			for sgn: float in [1.0, -1.0]:
				var sd := Vector3(-f.z, 0, f.x) * sgn
				var kb: float = road.width * 0.5
				var sw: float = road.sidewalk_width
				var ok := sw >= 1.5
				var along := -15.0
				while ok and along <= 15.0:
					for acr: float in [0.4, sw - 0.3]:
						if not _on_sidewalk(space, mid + f * along + sd * (kb + acr)):
							ok = false
					for acr: float in [sw + 1.0, sw + 3.0, sw + 5.0]:
						var p := mid + f * along + sd * (kb + acr)
						var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 40.0, p + Vector3.DOWN * 40.0, 1)
						var r := space.intersect_ray(q)
						if r.is_empty() or not String(r.collider.name) in ["TerrainCollision", "SidewalkCollision"] or r.normal.y < 0.9:
							ok = false
					along += 1.5
				if ok:
					var g := space.intersect_ray(PhysicsRayQueryParameters3D.create(mid + Vector3.UP * 40.0, mid + Vector3.DOWN * 40.0, 1))
					c0 = Vector3(mid.x, g.position.y if not g.is_empty() else mid.y, mid.z)
					road_fwd = f
					side = sd
					kerb = kb
					found = true
					break
			if found:
				break
	if not found:
		print("PROBE no clean stretch of sidewalk found")
		quit()
		return
	print("PROBE sidewalk at %s, kerb %.1f m from the road's middle" % [c0, kerb])
	player.teleport(c0 + road_fwd * 30.0 + Vector3.UP * 0.3, 0.0)
	# parked cars by the stretch would be in the way (they move with every bake)
	for n in get_nodes_in_group("vehicles"):
		if (n as Node3D).global_position.distance_to(c0) < 50.0:
			(n as Node).queue_free()
	var only := OS.get_environment("ONLY")
	for id in VehicleCatalog.IDS:
		if only != "" and id != only:
			continue
		if OS.get_environment("PROFILE") != "" and id == VehicleCatalog.IDS[0]:
			var prof := "PROFILE"
			var y0 := 0.0
			for k in 61:
				var l := -9.0 + k * 0.25
				var pp := c0 + side * (kerb + l)
				var hh := space.intersect_ray(PhysicsRayQueryParameters3D.create(pp + Vector3.UP * 5.0, pp + Vector3.DOWN * 5.0, 1))
				var yy: float = hh.position.y if not hh.is_empty() else NAN
				if k == 0:
					y0 = yy
				prof += " %.2f:%.2f" % [l, yy - y0]
			print(prof)
		var line := "PROBE %-15s" % id
		for ang: float in ANGLES:
			for thr: float in THROTTLES:
				var v := main.call("spawn_vehicle_near_player", id) as Vehicle
				await _frames(5)
				# heading: angle `ang` off the kerb line, towards it
				var a := deg_to_rad(ang)
				var head := (road_fwd * cos(a) + side * sin(a)).normalized()
				var half: Vector3 = v.get_meta("half_size", Vector3(1, 1, 2.5))
				var run := float(OS.get_environment("DIST")) if OS.get_environment("DIST") != "" else 4.0
				var at := c0 + side * (kerb - run * sin(a) - half.z * sin(a)) - road_fwd * run * cos(a)
				var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP * 3.0, at + Vector3.DOWN * 5.0, 1))
				if not hit.is_empty():
					at.y = hit.position.y
				v.global_transform = Transform3D(Basis.looking_at(head, Vector3.UP), at + Vector3.UP * 0.6)
				v.linear_velocity = Vector3.ZERO
				v.angular_velocity = Vector3.ZERO
				v.reset_physics_interpolation()
				v.set_driver(main)
				await _frames(40)
				v.throttle = thr
				var kmh := float(OS.get_environment("SPEED")) if OS.get_environment("SPEED") != "" else 0.0
				if kmh > 0.0:
					v.linear_velocity = head * kmh / 3.6
				v.sparks_count = 0
				var up := false
				var spd_at := 0.0
				var t_up := 0.0
				var road_y := at.y
				for f in 60 * 5:
					await physics_frame
					if OS.get_environment("TRACE") != "" and f % int(OS.get_environment("TRACE")) == 0 and (OS.get_environment("TANG") == "" or int(OS.get_environment("TANG")) == int(ang)):
						var rel := v.global_position - c0
						var comps := []
						for w: Dictionary in v._wheels:
							comps.append("%.2f" % float(w.comp))
						print("TRACE %2.0f° f%3d lat %.2f along %.2f y %.2f spd %.1f yaw %.0f pitch %.1f wheels %d comp %s sparks %d" % [ang, f, rel.dot(side) - kerb, rel.dot(road_fwd), v.global_position.y - at.y, v.speed() * 3.6, rad_to_deg((-v.global_basis.z).signed_angle_to(road_fwd, Vector3.UP)), rad_to_deg(asin(clampf((-v.global_basis.z).y, -1, 1))), v.grounded_wheels, " ".join(comps), v.sparks_count])
					# up: the whole car past the kerb line, and riding the 15 cm higher (judged from the
					# car itself: a ray down from above would hit its own body)
					var rel := v.global_position - c0
					var past: float = rel.dot(side) - kerb
					if f == 0:
						road_y = 0.0
						for w: Node3D in v.get_node("Visual/Wheels").get_children():
							road_y += w.global_position.y
						road_y /= v.get_node("Visual/Wheels").get_child_count()
					var need := 0
					var ok := 0
					for w: Node3D in v.get_node("Visual/Wheels").get_children():
						if w.get_meta("front", false) or v.is_bike():
							need += 1
							var wr := w.global_position - c0
							if wr.dot(side) - kerb > 0.35 and w.global_position.y > road_y + 0.1:
								ok += 1
					if ok == need:
						up = true
						spd_at = v.speed() * 3.6
						t_up = f / 60.0
						break
				line += "  %2.0f°/%3.0f%%: %s" % [ang, thr * 100, ("up %.1fs" % t_up) if up else "STUCK %2.0fkm/h" % (v.speed() * 3.6)]
				if not up:
					var o := v.global_position + Vector3.UP * 0.9
					var ah := space.intersect_ray(PhysicsRayQueryParameters3D.create(o, o - v.global_basis.z * 4.5, 0xFFFFFFFF, [v.get_rid()]))
					if not ah.is_empty():
						line += " (in front: %s/%s at %.1f m)" % [(ah.collider as Node).get_parent().name, (ah.collider as Node).name, o.distance_to(ah.position)]
				if v.sparks_count > 0:
					var owner_id := v.shape_find_owner(v.spark_shape) if v.spark_shape >= 0 else -1
					line += " SPARKS x%d (%s at %s)" % [v.sparks_count, (v.shape_owner_get_owner(owner_id) as Node).name if owner_id >= 0 else "?", "%s vs %s" % [v.spark_at.snapped(Vector3.ONE * 0.01), v.spark_with]]
				v.throttle = 0.0
				v.set_driver(null)
				v.queue_free()
				await _frames(3)
		print(line)
	quit()
