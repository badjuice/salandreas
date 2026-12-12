extends SceneTree
## Weapons (v0.16): ammo and clips, semi-auto vs automatic fire, reloads, the mouse wheel and
## the weapon wheel, aiming, hurting and killing a pedestrian (cash drop), grenades, molotovs,
## bottles and calçada stones, pickups, losing the guns when WASTED, the baked pickup spots.
##   godot --headless --script res://tests/test_weapons.gd

var failures := 0
var main: Node3D
var player: Player


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	player = main.get_node("Player")
	player.use_device_input = false
	# guns only here: the police (test_police.gd) would come for the killings and arrest
	var w := main.get_node_or_null("Wanted")
	if w:
		w.free()
	await _frames(90)
	var st := player.stats
	st.god_mode = true

	# --- inventory -----------------------------------------------------------------
	_check(st.weapon == "fists" and st.arsenal.size() == 1, "start with fists only")
	st.give_weapon("pistol", 68)
	_check(st.weapon == "pistol", "picking up a gun with bare fists equips it")
	_check(st.clip() == 17 and st.reserve() == 51, "pistol: 17 in the clip, 51 in reserve (got %d/%d)" % [st.clip(), st.reserve()])
	_check(GameHud.ammo_text(st) == "17 / 51", "HUD ammo reads clip / reserve 17 / 51 (got %s)" % GameHud.ammo_text(st))
	st.give_weapon("smg", 150)
	_check(st.weapon == "pistol", "a second gun doesn't switch away from the first")

	# --- aiming ----------------------------------------------------------------------
	player.lock_input = true
	player.move_input = Vector2(0, 1)
	player.sprint_input = true
	await _frames(40)
	_check(player.gun.aiming and player.camera_rig.aiming, "RMB with a gun aims (over-the-shoulder camera)")
	_check(player.horizontal_speed() <= player.fight_speed + 0.2, "aiming only walks, even with sprint held (%.2f m/s)" % player.horizontal_speed())
	player.move_input = Vector2.ZERO
	player.sprint_input = false
	await _frames(20)

	# --- semi-auto: one shot per click ----------------------------------------------
	var shots0 := player.gun.shots
	player.attack_input = true
	await _frames(40)
	player.attack_input = false
	await _frames(5)
	_check(player.gun.shots - shots0 == 1, "pistol: holding LMB fires once (got %d)" % (player.gun.shots - shots0))
	_check(st.clip() == 16, "a shot takes a round from the clip (clip %d)" % st.clip())
	# clicks as fast as the gun allows
	shots0 = player.gun.shots
	for k in 4:
		player.attack_input = true
		await _frames(2)
		player.attack_input = false
		await _frames(20)
	_check(player.gun.shots - shots0 == 4, "pistol: four clicks, four shots (got %d)" % (player.gun.shots - shots0))

	# --- automatic -------------------------------------------------------------------
	player.switch_input = 1
	await _frames(3)
	_check(st.weapon == "smg", "mouse wheel: next weapon (got %s)" % st.weapon)
	shots0 = player.gun.shots
	player.attack_input = true
	await _frames(30)
	player.attack_input = false
	await _frames(3)
	var burst := player.gun.shots - shots0
	_check(burst >= 5 and burst <= 8, "SMG: held LMB fires a burst (%d in 0.5 s)" % burst)

	# --- reloads ---------------------------------------------------------------------
	st.arsenal.smg.clip = 1
	player.attack_input = true
	await _frames(3)
	player.attack_input = false
	_check(st.clip() == 0 and player.gun.reloading > 0.0, "an empty clip reloads by itself")
	await _frames(int(float(WeaponCatalog.get_spec("smg").reload) * 60.0) + 10)
	_check(st.clip() == 50, "after the reload the clip is full (%d)" % st.clip())
	st.arsenal.smg.clip = 20
	var before := st.reserve()
	player.reload_input = true
	await _frames(2)
	player.reload_input = false
	await _frames(int(float(WeaponCatalog.get_spec("smg").reload) * 60.0) + 10)
	_check(st.clip() == 50 and st.reserve() == before - 30, "R tops the clip up from the reserve (%d, reserve %d)" % [st.clip(), st.reserve()])
	st.arsenal.smg.ammo = 0
	st.arsenal.smg.clip = 0
	shots0 = player.gun.shots
	player.attack_input = true
	await _frames(10)
	player.attack_input = false
	_check(player.gun.shots == shots0, "no ammo at all: the gun only clicks")
	player.switch_input = 1
	await _frames(3)
	_check(st.weapon == "fists", "the wheel wraps round to fists (got %s)" % st.weapon)
	player.switch_input = -1
	await _frames(3)
	_check(st.weapon == "smg", "wheel back: previous weapon (got %s)" % st.weapon)
	st.set_weapon("pistol")
	player.lock_input = false
	await _frames(20)
	_check(not player.gun.aiming, "letting go of RMB stops aiming")

	# --- a pedestrian ------------------------------------------------------------------
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var ped := Pedestrian.create(rng)
	main.add_child(ped)
	_face_open_ground()
	await _frames(2)
	var fwd := -player.camera_rig.yaw_basis().z
	var at := player.global_position + fwd * 6.0
	ped.place_at(Transform3D(Basis(Vector3.UP, player.camera_rig.yaw() + PI), at), "stand")
	await _frames(30)
	var h0 := ped.health
	player.lock_input = true
	var killed := false
	for k in 600:
		var aim := ped.global_position + Vector3.UP * 1.1 - player.camera_rig.camera.global_position
		player.camera_rig.yaw_node.rotation.y = atan2(-aim.x, -aim.z)
		player.camera_rig.pitch_node.rotation.x = atan2(aim.y, Vector2(aim.x, aim.z).length())
		player.attack_input = k > 30 and k % 20 < 2
		await _frames(1)
		if k == 40:
			_check(player.gun.target_alive, "the crosshair turns red over a living person")
		if ped.is_dead():
			killed = true
			break
	player.attack_input = false
	player.lock_input = false
	_check(ped.health < h0, "bullets hurt a pedestrian (%.0f -> %.0f)" % [h0, ped.health])
	_check(killed, "enough bullets kill them")
	await _frames(100)
	var cash := 0
	for p in get_nodes_in_group("pickups"):
		if p.get("kind") == "cash" and (p as Node3D).global_position.distance_to(ped.global_position) < 4.0:
			cash += 1
	_check(cash == 1, "a dead pedestrian drops cash (%d)" % cash)

	# --- pickups ------------------------------------------------------------------------
	st.god_mode = false
	st.damage(50.0)
	var hp := st.health
	var heart := Pickup.make("health")
	main.add_child(heart)
	heart.global_position = player.global_position + fwd * 2.0
	await _frames(10)
	player.move_input = Vector2(0, 0.5)
	await _frames(60)
	player.move_input = Vector2.ZERO
	_check(st.health > hp, "walking through a heart heals (%.0f -> %.0f)" % [hp, st.health])
	_check(not heart.is_available(), "a taken pickup is gone until it comes back")
	var gun := Pickup.make("assault_rifle")
	main.add_child(gun)
	gun.global_position = player.global_position
	await _frames(20)
	_check(st.has_weapon("assault_rifle") and st.reserve("assault_rifle") + st.clip("assault_rifle") == 120, "a gun pickup gives the gun and its ammo")
	var full := Pickup.make("armor")
	st.set_armor(100.0)
	main.add_child(full)
	full.global_position = player.global_position
	await _frames(20)
	_check(full.is_available(), "full armour: the armour pickup stays")

	# --- the weapon wheel ------------------------------------------------------------------
	var wheel: WeaponWheel = main.get_node("HUD/WeaponWheel")
	st.set_weapon("fists")
	var ts := Engine.time_scale
	_check(wheel.open_wheel() and WeaponWheel.open, "MMB opens the weapon wheel")
	_check(Engine.time_scale < ts * 0.5, "the game slows down while it's open (%.2f)" % Engine.time_scale)
	# the rifle class slot holds the assault rifle
	wheel.point(WeaponWheel.slot_direction("rifle") * 100.0)
	_check(wheel.selected == "assault_rifle", "pointing at a slot highlights it (%s)" % wheel.selected)
	wheel.point(WeaponWheel.slot_direction("heavy") * 300.0)
	_check(wheel.selected == "assault_rifle", "an empty class (heavy) can't be picked")
	wheel.close_wheel(true)
	_check(st.weapon == "assault_rifle" and not WeaponWheel.open and is_equal_approx(Engine.time_scale, ts), "letting go takes it out, full speed again")

	# --- thrown weapons -----------------------------------------------------------------
	st.god_mode = true
	var rng2 := RandomNumberGenerator.new()
	rng2.seed = 9
	var victims: Array[Pedestrian] = []
	var spot := player.global_position + fwd * 9.0
	for k in 3:
		var pv := Pedestrian.create(rng2)
		main.add_child(pv)
		pv.place_at(Transform3D(Basis(), _ground(spot + Vector3(k - 1, 0, 0) * 1.2)), "stand")
		victims.append(pv)
	await _frames(20)
	st.give_weapon("grenade", 2)
	st.set_weapon("grenade")
	_check(GameHud.ammo_text(st) == "2", "HUD shows how many grenades (%s)" % GameHud.ammo_text(st))
	var gaim := spot - player.camera_rig.camera.global_position
	player.camera_rig.yaw_node.rotation.y = atan2(-gaim.x, -gaim.z)
	player.camera_rig.pitch_node.rotation.x = deg_to_rad(-8.0)
	player.lock_input = true
	await _frames(20)
	var thrown0 := player.gun.thrown
	player.attack_input = true
	await _frames(20)
	player.attack_input = false
	await _frames(3)
	_check(player.gun.thrown == thrown0 + 1 and st.reserve() == 1, "hold and let go throws one grenade (left %d)" % st.reserve())
	var g := player.gun.last_thrown
	_check(is_instance_valid(g) and g.linear_velocity.length() > 5.0, "the grenade flies")
	await _frames(int(3.2 * 60.0))
	_check(not is_instance_valid(g), "it goes off after the fuse")
	var downs := 0
	for pv in victims:
		if pv.is_down():
			downs += 1
	_check(downs >= 2, "the blast throws the people near it down (%d of 3)" % downs)
	player.lock_input = false
	# a stone: hits hard enough to hurt
	st.give_weapon("rock", 3)
	st.set_weapon("rock")
	var target := Pedestrian.create(rng2)
	main.add_child(target)
	var tp := player.global_position + player.camera_rig.yaw_basis() * Vector3(0, 0, -4.0)
	tp = _ground(tp)
	target.place_at(Transform3D(Basis(), tp), "stand")
	await _frames(20)
	var th0 := target.health
	var stone := Throwable.launch(main, "rock", tp + Vector3(0, 1.3, 2.0), Vector3(0, 0, -12.0).rotated(Vector3.UP, 0.0), player)
	stone.global_position = tp + (player.global_position - tp).normalized() * 1.5 + Vector3.UP * 1.2
	stone.linear_velocity = (tp + Vector3.UP * 1.0 - stone.global_position).normalized() * 14.0
	await _frames(30)
	_check(target.health < th0, "a calçada stone hurts (%.0f -> %.0f)" % [th0, target.health])
	await _frames(30)
	_check(is_instance_valid(stone), "the stone stays on the ground")
	# a bottle breaks on the ground
	var bottle := Throwable.launch(main, "bottle", player.global_position + Vector3.UP * 2.0 + fwd * 2.0, Vector3.DOWN * 6.0, player)
	await _frames(40)
	_check(not is_instance_valid(bottle), "a bottle breaks when it lands")
	# a molotov lights the ground and burns whoever stands in it
	var burner := Pedestrian.create(rng2)
	main.add_child(burner)
	var bp := player.global_position + fwd * 11.0      # in the open ground found above, past the others
	bp = _ground(bp)
	burner.place_at(Transform3D(Basis(), bp), "stand")
	await _frames(20)
	var mol := Throwable.launch(main, "molotov", bp + Vector3.UP * 2.5, Vector3.DOWN * 5.0, player)
	await _frames(40)
	var fires := 0
	for n in main.get_children():
		if n is FirePatch:
			fires += 1
	_check(not is_instance_valid(mol) and fires >= 1, "a molotov breaks and starts a fire (%d)" % fires)
	await _frames(240)
	_check(burner.health < Pedestrian.MAX_HEALTH, "someone caught in the fire burns (%.0f)" % burner.health)
	await _frames(240)
	var dead_cash := 0
	for p in get_nodes_in_group("pickups"):
		if p.get("kind") == "cash" and (p as Node3D).global_position.distance_to(spot) < 15.0:
			dead_cash += 1
	_check(dead_cash >= 1, "people killed by a grenade or fire drop cash too (%d)" % dead_cash)

	# --- WASTED -------------------------------------------------------------------------
	st.revive(0)
	_check(st.weapon == "fists" and st.arsenal.size() == 1, "WASTED: the guns are lost")

	# --- baked pickup spots ----------------------------------------------------------------
	var map := MapData.new()
	map.load_dir("res://data/espargos")
	var spots := main.get_node("World").get_node_or_null("PickupSpawns")
	_check(spots != null and spots.get_child_count() >= 15, "pickup spots in the world (%d)" % (spots.get_child_count() if spots else 0))
	var bad := 0
	var kinds := {}
	if spots:
		for mk: Marker3D in spots.get_children():
			var p := mk.global_position
			kinds[mk.get_meta("kind")] = true
			if map.inside_building(Vector2(p.x, p.z), 0.3):
				bad += 1
	_check(bad == 0, "no pickup inside a building (%d)" % bad)
	_check(kinds.size() >= 11, "every kind of pickup is placed (%d kinds)" % kinds.size())
	_check(spots.get_child_count() >= 40, "pickups scattered all over (%d)" % spots.get_child_count())
	await _reload_run_aim(st)
	print("weapons: %d failures" % failures)
	quit(1 if failures else 0)


## Empty the clip while aiming (the reload starts), run until it's done, aim again: the
## reload clip must not be playing any more and the gun fires.
func _reload_run_aim(st: PlayerStats) -> void:
	player.teleport(player.global_position + Vector3(0, 0.5, 0), 0.0)
	st.give_weapon("pistol", 60)
	st.set_weapon("pistol")
	await _frames(20)
	player.lock_input = true
	await _frames(20)
	while st.clip() > 0:
		player.attack_input = true
		await _frames(2)
		player.attack_input = false
		await _frames(14)
	await _frames(4)
	_check(player.gun.reloading > 0.0, "an empty clip starts a reload")
	player.lock_input = false
	player.sprint_input = true
	player.move_input = Vector2(0, 1)
	await _frames(20)
	var tree0: AnimationTree = player.find_child("AnimationTree", true, false)
	_check(bool(tree0.get("parameters/move/reload/active")), "the reload shows on the run too")
	await _frames(int(float(WeaponCatalog.get_spec("pistol").reload) * 60.0))
	player.sprint_input = false
	player.move_input = Vector2.ZERO
	_check(st.clip() > 0 and player.gun.reloading <= 0.0, "the reload finished while running (clip %d)" % st.clip())
	player.lock_input = true
	await _frames(20)
	var tree: AnimationTree = player.find_child("AnimationTree", true, false)
	var active: bool = tree.get("parameters/aim/reload/active")
	_check(not active, "aiming again after the reload: no reload clip playing")
	var shots0 := player.gun.shots
	player.attack_input = true
	await _frames(3)
	player.attack_input = false
	await _frames(5)
	_check(player.gun.shots > shots0, "and the gun fires")
	player.lock_input = false


## Turn the camera to the first direction with 14 m of open ground in front (a parked car or
## a wall in the way would take the shots and throws meant for the test pedestrian).
func _face_open_ground() -> void:
	var space := player.get_world_3d().direct_space_state
	var o := player.global_position + Vector3.UP * 1.2
	for i in 16:
		var yaw := player.camera_rig.yaw() + TAU * i / 16.0
		var d := Vector3(-sin(yaw), 0, -cos(yaw))
		var clear := true
		for side in [-1.2, 0.0, 1.2]:
			var off: Vector3 = d.cross(Vector3.UP) * side
			var q := PhysicsRayQueryParameters3D.create(o + off, o + off + d * 14.0)
			q.exclude = [player.get_rid()]
			if not space.intersect_ray(q).is_empty():
				clear = false
		if clear:
			player.camera_rig.yaw_node.rotation.y = yaw
			return


## The ground under p (the start street slopes: people placed at the player's height can end up
## inside the hill and drop through it).
func _ground(p: Vector3) -> Vector3:
	var space := player.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 4.0, p + Vector3.DOWN * 6.0, 1)
	var hit := space.intersect_ray(q)
	return hit.position + Vector3.UP * 0.05 if not hit.is_empty() else p


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1
