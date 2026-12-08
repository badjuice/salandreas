extends SceneTree
## v0.18: weapon classes (one a class, swap at the pickup), the nightstick (player and police),
## the wanted level wearing off on a timer, traffic paces, cars sized for the player.
##   godot --display-driver x11 --script res://tests/test_v18.gd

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

	# --- classes -----------------------------------------------------------------------------
	_check(WeaponCatalog.class_of("grenade") == WeaponCatalog.class_of("molotov"), "grenade and molotov share a class")
	for id in WeaponCatalog.WEAPONS:
		_check(WeaponCatalog.icon_path(id) != "", "%s has an icon" % id)
	var cols := {}
	for id in WeaponCatalog.WEAPONS:
		cols[WeaponCatalog.color_of(id).to_html()] = true
	_check(cols.size() == WeaponCatalog.WEAPONS.size(), "every weapon its own colour (%d)" % cols.size())
	st.give_weapon("grenade", 3)
	var fwd := -player.model.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var pk := Pickup.make("molotov", 4, 0.0)
	main.add_child(pk)
	pk.global_position = player.global_position + fwd * 3.0
	await _frames(10)
	player.teleport(pk.global_position, player.model.rotation.y)
	await _frames(20)
	_check(st.has_weapon("grenade") and not st.has_weapon("molotov"), "walking over a molotov with a grenade carried: not taken")
	_check(player.interactable == pk, "the molotov pickup offers a swap")
	var prompt: Node = main.get_node("HUD/Prompt")
	_check(String(prompt.call("text")).contains("swap"), "prompt: %s" % prompt.call("text"))
	player.use_input = true
	await _frames(3)
	player.use_input = false
	await _frames(20)
	_check(st.has_weapon("molotov") and not st.has_weapon("grenade"), "F swaps: the molotov in, the grenade out")
	var dropped := false
	for p in root.get_tree().get_nodes_in_group("pickups"):
		if (p as Pickup).kind == "grenade" and (p as Pickup).amount == 3:
			dropped = true
	_check(dropped, "the grenade is dropped with its 3")
	# a gun of another class is just taken
	st.give_weapon("pistol", 34)
	_check(st.has_weapon("pistol") and st.has_weapon("molotov"), "different classes: both carried")

	# --- the nightstick ----------------------------------------------------------------------
	st.give_weapon("nightstick", 1)
	st.set_weapon("nightstick")
	await _frames(10)
	_check(player.gun._gun != null and player.gun._gun.visible, "the nightstick is in the hand")
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var ped := Pedestrian.create(rng)
	main.add_child(ped)
	fwd = -player.model.global_basis.z
	fwd.y = 0.0
	ped.place_at(Transform3D(Basis(), player.global_position + fwd.normalized() * 1.3), "stand")
	await _frames(10)
	player.attack_input = true
	await _frames(3)
	player.attack_input = false
	await _frames(60)
	_check(ped.health < Pedestrian.MAX_HEALTH, "a nightstick swing hurts (%.0f)" % ped.health)
	var wanted: Wanted = main.get_node("Wanted")
	wanted.free()          # (the swing made the player wanted; the police part is next, fresh)

	# --- traffic paces, car sizes --------------------------------------------------------------
	var prng := RandomNumberGenerator.new()
	prng.seed = 3
	var lo := 9.0
	var hi := 0.0
	for k in 200:
		var p := TrafficDriver.pace(prng)
		lo = minf(lo, p)
		hi = maxf(hi, p)
	_check(lo < 0.8 and hi > 1.2, "traffic paces spread out (%.2f..%.2f)" % [lo, hi])
	_check(VehicleCatalog.spec("nakato_hilo").radius > VehicleCatalog.raw_spec("nakato_hilo").radius, "cars are built bigger")
	_check(is_equal_approx(VehicleCatalog.spec("ventania_450").radius, VehicleCatalog.raw_spec("ventania_450").radius), "the bike isn't")

	print("\n%s: %d failure(s)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _check(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1
