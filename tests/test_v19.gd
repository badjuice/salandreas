extends SceneTree
## v0.19: hit markers (hit, headshot, kill), the centre dot, an empty car slowing down fast,
## the same drop hurting the same with the weapon wheel open, more parked vehicles, no legend
## by the museum model, the UI stretching with the window, the merged north of town.
##   godot --display-driver x11 --script res://tests/test_v19.gd

var main: Node3D
var player: Player
var failures := 0


func _initialize() -> void:
	TrafficManager.in_scripts = true
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	player = main.get_node("Player")
	player.use_device_input = false
	await _frames(120)
	var st := player.stats
	st.god_mode = true
	(main.get_node("Wanted") as Node).set_physics_process(false)

	# --- settings and data -------------------------------------------------------------------
	_check(str(ProjectSettings.get_setting("display/window/stretch/mode")) == "canvas_items", "the UI stretches with the window")
	var parked := 0
	for n in get_nodes_in_group("vehicles"):
		if not (n as Node).has_meta("traffic"):
			parked += 1
	_check(parked >= 45, "lots of parked vehicles (%d)" % parked)
	var museum := main.find_child("Museum", true, false)
	var legend := false
	if museum:
		for l in museum.find_children("*", "Label3D", true, false):
			if (l as Label3D).text == "VEHICLES" or (l as Label3D).text.begins_with("■"):
				legend = true
	_check(museum != null and not legend, "the museum model has no vehicle legend")
	var meta := JSON.parse_string(FileAccess.get_file_as_string("res://data/espargos/meta.json")) as Dictionary
	_check((meta.size as Array)[1] > 3000.0, "the map reaches north (%.0f m deep)" % (meta.size as Array)[1])

	# --- hit markers ---------------------------------------------------------------------------
	var kinds := []
	player.gun.marker.connect(func(k: String) -> void: kinds.append(k))
	st.give_weapon("pistol", 60)
	st.set_weapon("pistol")
	await _frames(10)
	var ped := _nearest_ped()
	_check(ped != null, "someone to shoot")
	if ped:
		var spec := WeaponCatalog.get_spec("pistol")
		ped.health = 100.0
		player.gun._impact({"collider": ped, "position": ped.global_position + Vector3.UP * 1.1, "normal": Vector3.BACK}, Vector3.FORWARD, spec)
		_check(kinds.size() == 1 and kinds[0] == "hit", "a body shot: hit marker (%s)" % [kinds])
		ped.health = 100.0
		for i in 240:
			if not ped.is_down():
				break
			await physics_frame
		player.gun._impact({"collider": ped, "position": ped.global_position + Vector3.UP * 1.65, "normal": Vector3.BACK}, Vector3.FORWARD, spec)
		_check(kinds.size() == 2 and kinds[1] == "head", "a headshot that doesn't kill: head marker (%s)" % [kinds])
		ped.health = 1.0
		player.gun._impact({"collider": ped, "position": ped.global_position + Vector3.UP * 1.1, "normal": Vector3.BACK}, Vector3.FORWARD, spec)
		_check(kinds.size() == 3 and kinds[2] == "kill", "a killing shot: kill marker (%s)" % [kinds])
		var cross: Crosshair = main.get_node("HUD/Crosshair")
		_check(cross.visible, "the crosshair shows the marker")
	# the centre dot on foot, not aiming
	var cross2: Crosshair = main.get_node("HUD/Crosshair")
	await _frames(40)
	_check(cross2.visible and not player.gun.aiming, "the centre dot shows on foot")

	# --- an empty car runs down quickly ------------------------------------------------------
	var v := _clear_car()
	_check(v != null, "a parked car with 60 m of clear road ahead")
	if v:
		v.global_position = v.global_position + Vector3.UP * 0.4
		await _frames(30)
		v.handbrake = false          # as after a bail: nobody pulled it
		v.linear_velocity = -v.global_basis.z * 14.0
		var t := 0
		while v.linear_velocity.length() > 0.5 and t < 900:
			await _frames(1)
			t += 1
		_check(t > 150 and t < 420, "an empty car at 50 km/h stops in %.1f s (coasting alone would take ~15 s)" % (t / 60.0))

	# --- the same drop, with and without the weapon wheel --------------------------------------
	var wheel: WeaponWheel = main.get_node("HUD/WeaponWheel")
	var start := player.global_position
	var hurt := []
	st.god_mode = false
	for with_wheel in [false, true]:
		st.health = 100.0
		player.teleport(start + Vector3(0, 7.0, 0), 0.0)
		await _frames(2)
		if with_wheel:
			wheel.open_wheel()
		var t2 := 0
		while (not player.is_on_floor() or t2 < 5) and t2 < 900:
			await _frames(1)
			t2 += 1
		await _frames(60)
		if wheel.open:
			wheel.close_wheel(false)
		hurt.append(100.0 - st.health)
		await _frames(120)
	st.god_mode = true
	_check(absf(hurt[0] - hurt[1]) < 3.0, "a 7 m drop: %.1f HP without the wheel, %.1f with it" % hurt)

	print("v19: %d failures" % failures)
	quit(1 if failures else 0)


func _nearest_ped() -> Pedestrian:
	var best: Pedestrian = null
	var bd := INF
	for n in get_nodes_in_group("pedestrians"):
		var p := n as Pedestrian
		if p and not p is Police and not p.is_dead() and not p.is_down():
			var d := p.global_position.distance_to(player.global_position)
			if d < bd:
				bd = d
				best = p
	return best


func _nearest_car() -> Vehicle:
	var best: Vehicle = null
	var bd := INF
	for n in get_nodes_in_group("vehicles"):
		var v := n as Vehicle
		if v and v.has_doors() and not v.has_meta("traffic") and v.driver == null:
			var d := v.global_position.distance_to(player.global_position)
			if d < bd:
				bd = d
				best = v
	return best


## The nearest parked car with nothing in front of it for 60 m and level ground there (it is
## pushed forward and must roll to a stop by itself, not into something).
func _clear_car() -> Vehicle:
	var cars: Array = []
	for n in get_nodes_in_group("vehicles"):
		var v := n as Vehicle
		if v and v.has_doors() and not v.has_meta("traffic") and v.driver == null:
			cars.append(v)
	cars.sort_custom(func(a: Vehicle, b: Vehicle) -> bool:
		return a.global_position.distance_to(player.global_position) < b.global_position.distance_to(player.global_position))
	var space := player.get_world_3d().direct_space_state
	for v: Vehicle in cars:
		var f := -v.global_basis.z
		f = Vector3(f.x, 0, f.z).normalized()
		var from := v.global_position + Vector3.UP * 0.9 + f * 3.0
		var q := PhysicsRayQueryParameters3D.create(from, from + f * 60.0, 1 | 4 | 8 | 16, [v.get_rid()])
		if not space.intersect_ray(q).is_empty():
			continue
		var g := PhysicsRayQueryParameters3D.create(v.global_position + f * 60.0 + Vector3.UP * 40.0, v.global_position + f * 60.0 + Vector3.DOWN * 40.0, 1)
		var hit := space.intersect_ray(g)
		if hit.is_empty() or absf((hit.position as Vector3).y - v.global_position.y) > 3.0:
			continue
		return v
	return null


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		failures += 1


func _frames(n: int) -> void:
	for i in n:
		await physics_frame
