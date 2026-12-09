extends SceneTree
## Police and the wanted level (v0.17): a killing gives a star, police come, a cop arrests the
## player at one star (BUSTED: weapons gone, a fine, let go at the police station), from two
## stars they shoot, and out of their sight the level drops. Patrol cops walk the streets.
##   godot --display-driver x11 --script res://tests/test_police.gd   (or --headless)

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
	var wanted: Wanted = main.get_node("Wanted")
	_check(wanted != null and Wanted.instance == wanted, "the wanted system is running")
	_check(st.wanted == 0, "not wanted at the start")

	# a killing: one star
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var victim := Pedestrian.create(rng)
	main.add_child(victim)
	var fwd := -player.model.global_basis.z
	victim.place_at(Transform3D(Basis(), player.global_position + fwd * 2.0), "stand")
	await _frames(10)
	victim.take_hit(500.0, player, "bullet")
	await _frames(5)
	_check(st.wanted >= 1, "killing someone: a star (%d)" % st.wanted)

	# police come for the player
	var t := 0
	while wanted.cops.is_empty() and t < 900:
		await _frames(10)
		t += 10
	_check(not wanted.cops.is_empty(), "police come after a wanted player (%d)" % wanted.cops.size())
	if not wanted.cops.is_empty():
		var c0: Police = wanted.cops[0]
		_check(c0._stick != null and c0._stick.visible and not c0._gun.visible, "at one star the cop has the nightstick out")
	_check(wanted.timer > 0.0 and wanted.timer <= Wanted.DECAY[1], "the star is on a timer (%.0f s left)" % wanted.timer)

	# one star: a cop runs up and arrests (BUSTED), let go at the police station
	st.give_weapon("pistol", 40)
	var money0 := st.money
	var busted := [false]
	wanted.busted.connect(func() -> void: busted[0] = true)
	var cop: Police = wanted.cops[0]
	cop.global_position = player.global_position + fwd * 6.0
	cop.reset_physics_interpolation()
	t = 0
	while not busted[0] and t < 600:
		await _frames(10)
		t += 10
	_check(busted[0], "a cop gets hold of the player at one star: BUSTED")
	await _frames(int(7.0 * 60.0))
	var station := (main as Node).call("building_spawn", "police") as Transform3D
	_check(player.global_position.distance_to(station.origin) < 6.0, "let go outside the police station (%.1f m)" % player.global_position.distance_to(station.origin))
	_check(st.wanted == 0 and not st.has_weapon("pistol") and st.money < money0, "no stars, no weapons, a fine ($%d -> $%d)" % [money0, st.money])
	_check(player.input_enabled, "control comes back")

	# two stars: they shoot
	st.god_mode = false
	st.set_health(100.0)
	st.set_wanted(2)
	var hp0 := st.health
	t = 0
	while st.health >= hp0 and t < 1500:
		await _frames(10)
		t += 10
		for c in wanted.cops:
			if is_instance_valid(c) and c.global_position.distance_to(player.global_position) > 18.0:
				c.global_position = player.global_position + (c.global_position - player.global_position).normalized() * 14.0
				c.reset_physics_interpolation()
	_check(st.health < hp0, "at two stars the police shoot (%.0f -> %.0f)" % [hp0, st.health])
	st.god_mode = true

	# out of sight: the level drops
	var m := MapData.new()
	m.load_dir("res://data/espargos")
	var isl := m.island("range")
	player.teleport(Vector3(isl.center.x, m.height_at(isl.center.x, isl.center.y) + 0.5, isl.center.y), 0.0)
	await _frames(30)
	_check(wanted.searching, "far from the police: they're searching (stars flash)")
	t = 0
	while st.wanted >= 2 and t < 60 * 30:
		await _frames(30)
		t += 30
	_check(st.wanted < 2, "out of sight long enough: a star goes (%d after %.0f s)" % [st.wanted, t / 60.0])

	# killing a cop: worse than killing anyone, and the pistol is left behind
	var w0 := st.wanted
	var c2 := Police.create_cop(rng)
	main.add_child(c2)
	c2.place_at(Transform3D(Basis(), player.global_position + Vector3(4.0, 0.0, 0.0)), "stand")   # out of the player's reach: the drop isn't picked up at once
	await _frames(10)
	var stood := c2.global_position
	c2.take_hit(500.0, player, "bullet")
	await _frames(int(2.0 * 60.0))
	_check(st.wanted >= w0 + 2, "killing a cop: at least two more stars (%d -> %d)" % [w0, st.wanted])
	var dropped := false
	for pk in root.get_tree().get_nodes_in_group("pickups"):
		var at := (pk as Node3D).global_position
		# by where the cop stood or by the body (the shot's push can carry the body a few metres)
		if (pk as Pickup).kind in ["pistol", "nightstick"] and minf(at.distance_to(stood), at.distance_to(c2.global_position)) < 3.0:
			dropped = true
	_check(dropped, "a dead cop drops what was in the hand (pistol or nightstick)")

	# patrol cops
	var share := TrafficManager.COP_SHARE
	_check(share > 0.0, "some of the people on the streets are police")
	print("\n%s: %d failure(s)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _check(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1
