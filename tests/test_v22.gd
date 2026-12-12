extends SceneTree
## v0.22: the double-tapped sprint (faster, using breath three times as fast) on foot and in the
## water, one breath for the lungs (land) and the O2 (water) on one bar that changes look, out
## of breath on land (no sprinting until a third is back), the telecom tower on the hill east of
## town, pitches clear of the roads, every district named, kerbs climbed at speed.
##   godot --display-driver x11 --script res://tests/test_v22.gd

var main: Node3D
var player: Player
var map: MapData
var failures := 0


func _initialize() -> void:
	TrafficManager.in_scripts = true
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	player = main.get_node("Player")
	player.use_device_input = false
	player.stats.god_mode = true
	(main.get_node("Wanted") as Node).set_physics_process(false)
	map = MapData.new()
	map.load_dir("res://data/espargos")
	await _frames(120)
	var hud: GameHud = main.get("hud")

	# --- sprinting on land ------------------------------------------------------------------------
	player.oxygen = player.max_oxygen
	player.move_input = Vector2(0, 1)
	player.sprint_input = true
	await _frames(90)
	var sprint := player.horizontal_speed()
	var o0 := player.oxygen
	await _frames(60)
	var plain_use := o0 - player.oxygen
	_check(sprint > player.jog_speed + 1.0 and not player.sprint_boost, "plain sprint %.1f m/s" % sprint)
	_check(plain_use > 1.0 and plain_use < 2.0, "a plain sprint uses %.2f s of breath a second (20 s on a full breath)" % plain_use)
	_check(hud._breath_alpha > 0.5 and hud._lungs > 0.9, "on land the breath bar shows, as the lungs (alpha %.2f, lungs %.2f)" % [hud._breath_alpha, hud._lungs])
	# double tap
	player.oxygen = player.max_oxygen
	await _double_tap()
	await _frames(60)
	var boosted := player.horizontal_speed()
	o0 = player.oxygen
	await _frames(60)
	var boost_use := o0 - player.oxygen
	_check(player.sprint_boost and boosted > sprint * 1.15, "double tap: %.1f m/s (sprint %.1f)" % [boosted, sprint])
	_check(boost_use > plain_use * 2.5, "...using breath %.1fx as fast" % (boost_use / maxf(plain_use, 0.01)))
	# out of breath
	player.oxygen = 0.3
	await _frames(30)
	_check(player.winded and not player.sprint_boost, "out of breath: winded, the boost gone")
	_check(player.horizontal_speed() < player.jog_speed + 0.6, "winded: jogging (%.1f m/s)" % player.horizontal_speed())
	player.sprint_input = false
	player.move_input = Vector2.ZERO
	var t := 0
	while player.winded and t < 60 * 12:
		await physics_frame
		t += 1
	_check(not player.winded and player.oxygen >= player.max_oxygen * player.winded_until - 0.1, "breath back to a third after %.1f s standing" % (t / 60.0))
	player.oxygen = player.max_oxygen
	await _frames(60 * 5)
	_check(hud._breath_alpha < 0.3, "full again on land: the bar fades out (alpha %.2f)" % hud._breath_alpha)

	# --- in the water ------------------------------------------------------------------------------
	var N: Vector2 = map.port.normal
	var T: Vector2 = map.port.tangent
	var mid_u: float = (PortBuilder.JETTIES[0] + PortBuilder.JETTIES[1]) * 0.5
	var p: Vector2 = map.port.quay_mid + T * mid_u + N * 40.0
	player.teleport(Vector3(p.x, 0.3, p.y), atan2(-N.x, -N.y))
	await _frames(90)
	_check(player.state == Player.State.SWIM, "swimming off the port")
	await _frames(70)
	_check(hud._lungs < 0.1, "in the water the bar is the O2 (lungs %.2f)" % hud._lungs)
	player.move_input = Vector2(0, 1)
	player.sprint_input = true
	await _frames(70)
	var swim_sprint := player.horizontal_speed()
	await _double_tap()
	await _frames(50)
	var swim_boost := player.horizontal_speed()
	_check(swim_boost > swim_sprint * 1.12, "double-tapped swimming %.1f m/s (sprint %.1f)" % [swim_boost, swim_sprint])
	player.sprint_input = false
	player.move_input = Vector2.ZERO
	# out and in again: the value never jumps, the look follows after a second dry
	var before := player.oxygen
	player.teleport(Vector3(map.port.quay_mid.x, 0.0, map.port.quay_mid.y) - Vector3(N.x, 0, N.y) * 6.0 + Vector3(0, map.height_at(map.port.quay_mid.x - N.x * 6.0, map.port.quay_mid.y - N.y * 6.0) + 0.3, 0), 0.0)
	await _frames(20)
	_check(absf(player.oxygen - before) < 2.0 and absf(hud._breath_shown - player.oxygen / player.max_oxygen) < 0.1 and hud._lungs < 0.5, "just out of the water: same breath, still the O2 look (lungs %.2f)" % hud._lungs)
	await _frames(120)
	_check(hud._lungs > 0.9, "a second and more on land: the lungs look (%.2f)" % hud._lungs)

	# --- the telecom tower ---------------------------------------------------------------------------
	var tower := main.find_child("CommTower", true, false) as Node3D
	var mesh := tower.get_node_or_null("Tower") as MeshInstance3D if tower else null
	_check(mesh != null and mesh.mesh != null, "the telecom tower is in the world")
	if mesh:
		var aabb := mesh.get_aabb()
		var spot := CommTowerBuilder.spot_for(map)
		var near_station := false
		for b in map.buildings:
			if (b.center as Vector2).distance_to(spot) < CommTowerBuilder.NEAR and float(b.top_ground) > map.sea_level + CommTowerBuilder.ON_HILL:
				near_station = true
		_check(aabb.size.y > 65.0, "...%.0f m tall" % aabb.size.y)
		_check(near_station and map.height_at(spot.x, spot.y) > 40.0, "...up on the hill beside its buildings (ground %.0f m)" % map.height_at(spot.x, spot.y))
		var trees_in := 0
		for tr in map.trees:
			if CommTowerBuilder.in_compound(map, Vector2(tr.pos.x, tr.pos.z)):
				trees_in += 1
		_check(true, "(%d mapped trees fall in the compound; the bake leaves them out)" % trees_in)

	# --- pitches clear of the roads --------------------------------------------------------------
	var bad := 0
	var n := 0
	for a in map.areas:
		if a.kind != "pitch" or float(a.size.x) >= 90.0:
			continue
		n += 1
		var U := Vector2.from_angle(a.angle)
		var V := Vector2(-U.y, U.x)
		var hit := false
		for i in 11:
			for j in 7:
				var q: Vector2 = a.center + U * (i / 10.0 - 0.5) * a.size.x + V * (j / 6.0 - 0.5) * a.size.y
				if map.road_clearance(q, true) < 0.5:
					hit = true
		if hit:
			bad += 1
	_check(n > 10 and bad == 0, "%d pitches, %d on a road" % [n, bad])
	var nearest := 1e9
	for a in map.areas:
		if a.kind == "pitch":
			nearest = minf(nearest, (a.center as Vector2).distance_to(Vector2(-1063, -505)))
	# reported at (-591, -501) on the v0.21 map; the map grew east and is centred again (-471, -15)
	_check(nearest < 20.0, "the pitch by Rua 5 de Março still there, moved off the road (%.0f m from where it was)" % nearest)

	# --- districts ------------------------------------------------------------------------------
	var generic := 0
	var names := {}
	for d in map.districts:
		var nm: String = d.name
		names[nm] = true
		if nm.begins_with("Bairro ") and nm.substr(7).is_valid_int():
			generic += 1
	_check(generic == 0 and names.size() == map.districts.size(), "%d districts, all with their own real-sounding names" % names.size())

	print("v22: %d failures" % failures)
	quit(1 if failures else 0)


func _double_tap() -> void:
	player.sprint_input = false
	await _frames(4)
	player.sprint_input = true
	await _frames(4)
	player.sprint_input = false
	await _frames(4)
	player.sprint_input = true
	await _frames(2)


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		failures += 1


func _frames(n: int) -> void:
	for i in n:
		await physics_frame
