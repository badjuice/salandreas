extends SceneTree
## v0.20: the slimmer weapon wheel with a shotgun slot, the Boca Bedj (one round, close range
## only), vehicles that smoke, catch fire and blow up (bullets, crashes, fire under them, chain
## reactions, the player blown out, traffic drivers running from a burning car), the red flash
## when hurt.
##   godot --display-driver x11 --script res://tests/test_v20.gd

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

	# --- the wheel ------------------------------------------------------------------------------
	_check("shotgun" in WeaponCatalog.CLASSES and WeaponCatalog.CLASSES.size() == 9, "a shotgun slot on the wheel (9 classes)")
	_check(WeaponWheel.RADIUS - WeaponWheel.INNER <= 100.0, "slimmer slices (%.0f px deep, were 170)" % (WeaponWheel.RADIUS - WeaponWheel.INNER))

	# --- Boca Bedj ------------------------------------------------------------------------------
	for id in ["boca_bedj_pistol", "boca_bedj_shotgun"]:
		var s := WeaponCatalog.get_spec(id)
		_check(int(s.clip) == 1, "%s: one round a magazine" % id)
		var near := WeaponCatalog.falloff(id, 2.0)
		var far := WeaponCatalog.falloff(id, 25.0)
		_check(near == 1.0 and far <= 0.11, "%s: full damage close (%.2f), next to none far (%.2f)" % [id, near, far])
		var mi := WeaponModel.build(id)
		_check(mi.mesh != null and mi.mesh.get_surface_count() >= 4, "%s: a model (%d materials)" % [id, mi.mesh.get_surface_count() if mi.mesh else 0])
		mi.free()
		_check(WeaponCatalog.icon_path(id) != "", "%s: an icon" % id)
	_check(WeaponCatalog.class_of("boca_bedj_pistol") == "handgun" and WeaponCatalog.class_of("boca_bedj_shotgun") == "shotgun", "pistol in the handgun class, shotgun in its own")
	st.give_weapon("boca_bedj_shotgun", 10)
	st.set_weapon("boca_bedj_shotgun")
	await _frames(5)
	_check(st.clip() == 1, "loaded with one shell")
	player.gun._fire(WeaponCatalog.get_spec("boca_bedj_shotgun"))
	_check(st.clip() == 0 and player.gun.reloading > 0.0, "one shot and it's reloading")
	await _frames(int((float(WeaponCatalog.get_spec("boca_bedj_shotgun").reload) + 0.3) * 60))
	_check(st.clip() == 1, "reloaded after %.1f s" % float(WeaponCatalog.get_spec("boca_bedj_shotgun").reload))
	var ped := _nearest_ped()
	if ped:
		var spec := WeaponCatalog.get_spec("boca_bedj_pistol")
		ped.health = 1000.0
		player.gun._impact({"collider": ped, "position": ped.global_position + Vector3.UP * 1.1, "normal": Vector3.BACK}, Vector3.FORWARD, spec, WeaponCatalog.falloff("boca_bedj_pistol", 2.0))
		var close := 1000.0 - ped.health
		ped.health = 1000.0
		player.gun._impact({"collider": ped, "position": ped.global_position + Vector3.UP * 1.1, "normal": Vector3.BACK}, Vector3.FORWARD, spec, WeaponCatalog.falloff("boca_bedj_pistol", 30.0))
		var far := 1000.0 - ped.health
		_check(close >= 60.0 and far <= 10.0, "Boca Bedj pistol: %.0f HP at 2 m, %.0f at 30 m" % [close, far])
		ped.health = 100.0

	# --- vehicle damage stages ------------------------------------------------------------------
	# at one end of the stadium pitch, facing down it (whatever is in front of the start street,
	# a house maybe, would catch the cars spawned ahead; the player steps back 30 m later)
	var smap := MapData.new()
	smap.load_dir("res://data/espargos")
	var SL := StadiumBuilder.layout(smap)
	var su: Vector2 = SL.U
	var sc: Vector2 = SL.c - su * (float(SL.hl) - 6.0)
	player.teleport(Vector3(sc.x, smap.height_at(sc.x, sc.y) + 0.3, sc.y), atan2(-su.x, -su.y))
	await _frames(10)
	var a := main.call("spawn_vehicle_near_player", "nakato_hilo") as Vehicle
	await _frames(60)
	_check(a != null and a.damage != null and a.damage.max_health == 1000.0, "a car has 1000 health")
	a.take_hit(300.0, player, "bullet")
	await _frames(2)
	_check(not _smoking(a), "70 %: no smoke yet")
	a.take_hit(100.0, player, "bullet")
	await _frames(2)
	_check(_smoking(a), "60 %: white smoke from the engine")
	a.take_hit(250.0, player, "bullet")
	await _frames(2)
	_check(a.power() < 1.0, "35 %: black smoke, the engine down on power")
	# three cars around it for the chain reaction: nearly touching, close, further off
	var b := main.call("spawn_vehicle_near_player", "nakato_aluguer") as Vehicle
	var b2 := main.call("spawn_vehicle_near_player", "nakato_dynamo") as Vehicle
	var b3 := main.call("spawn_vehicle_near_player", "nakato_hilo") as Vehicle
	await _frames(5)
	var ahs: Vector3 = a.get_meta("half_size")
	for pair in [[b, a.global_basis.x, ahs.x + (b.get_meta("half_size") as Vector3).x + 0.7],
			[b2, -a.global_basis.x, ahs.x + (b2.get_meta("half_size") as Vector3).x + 3.0],
			[b3, -a.global_basis.z, ahs.z + (b3.get_meta("half_size") as Vector3).z + 7.0]]:
		var o: Vehicle = pair[0]
		o.global_transform = Transform3D(a.global_basis, a.global_position + (pair[1] as Vector3) * float(pair[2]) + Vector3.UP * 0.4)
		o.reset_physics_interpolation()
	# the player stands well back
	player.teleport(_ground(a.global_position - a.global_basis.z * 30.0) + Vector3.UP * 0.5, 0.0)
	await _frames(60)
	a.take_hit(120.0, player, "bullet")
	await _frames(2)
	_check(a.on_fire(), "below 25 %: on fire")
	var y0 := a.global_position.y
	var top := y0
	var gaps := [VehicleDamage.gap_between(a, b), VehicleDamage.gap_between(a, b2), VehicleDamage.gap_between(a, b3)]
	for f in int((VehicleDamage.BURN_TIME + 1.5) * 60):
		await physics_frame
		top = maxf(top, a.global_position.y)
		if a.is_wrecked() and f % 10 == 0 and top - y0 > 0.5:
			break
	_check(a.is_wrecked() and a.engine_dead, "about %.0f s later it blew up: a wreck" % VehicleDamage.BURN_TIME)
	await _frames(40)
	top = maxf(top, a.global_position.y)
	_check(top - y0 > 0.5, "the blast threw it up (%.1f m)" % (top - y0))
	_check(b.is_wrecked(), "a car %.1f m away went up with it at once (chain reaction)" % gaps[0])
	_check(b2.on_fire() and not b2.is_wrecked(), "a car %.1f m away caught fire (the countdown, %.0f of %.0f left)" % [gaps[1], b2.damage.health, b2.damage.max_health])
	_check(not b3.on_fire() and b3.damage.health < b3.damage.max_health, "a car %.1f m away is only hurt (%.0f of %.0f left)" % [gaps[2], b3.damage.health, b3.damage.max_health])
	await _frames(int((VehicleDamage.BURN_TIME + 0.5) * 60))
	_check(b2.is_wrecked(), "and the burning one went up %.0f s later" % VehicleDamage.BURN_TIME)

	# --- crash damage ---------------------------------------------------------------------------
	var c := main.call("spawn_vehicle_near_player", "duna_cruiser") as Vehicle
	await _frames(60)
	var h0 := c.damage.health
	c.linear_velocity = -c.global_basis.z * 22.0
	await _frames(2)
	c.linear_velocity = Vector3.ZERO
	await _frames(3)
	_check(c.damage.health < h0 - 200.0, "a 22 m/s crash hurts it (%.0f -> %.0f)" % [h0, c.damage.health])

	# --- fire under a car -----------------------------------------------------------------------
	c.queue_free()                           # out of the way (the next car would land on it)
	await _frames(2)
	var d := main.call("spawn_vehicle_near_player", "nakato_hilo") as Vehicle
	await _frames(60)
	player.teleport(_ground(d.global_position - d.global_basis.z * 25.0) + Vector3.UP * 0.5, 0.0)
	await _frames(10)
	FirePatch.ignite(main, _ground(d.global_position + Vector3.UP * 0.5), 2.0, 6.0, 9.0, player)
	var lit := false
	for f in 9 * 60:
		await physics_frame
		if d.on_fire() or d.is_wrecked():
			lit = true
			break
	_check(lit, "a molotov fire under a car sets it alight")

	# --- the player blown out -------------------------------------------------------------------
	for old in [a, b, b2, b3, c, d]:
		if is_instance_valid(old):
			old.queue_free()
	await _frames(5)
	var e := main.call("spawn_vehicle_near_player", "nakato_aluguer") as Vehicle
	await _frames(60)
	await _enter(e)
	_check(player.state == Player.State.DRIVE, "in the van (state %s, interactable %s)" % [Player.State.keys()[player.state], player.interactable])
	st.god_mode = false
	st.set_armor(100.0)
	e.damage.explode()
	await _frames(30)
	_check(not player.in_vehicle() and (st.is_dead() or player.state == Player.State.RAGDOLL), "blown out of it when it went up (%s, %.0f HP)" % [Player.State.keys()[player.state], st.health])
	_check(e.is_wrecked() and not _can_enter(e), "a wreck can't be driven")
	await _frames(60 * 8)
	st.god_mode = true
	if st.is_dead():
		st.revive(0)
		await _frames(30)
	st.set_health(100.0)

	# --- a traffic driver runs from a burning car -----------------------------------------------
	var tv: Vehicle = null
	for n in get_nodes_in_group("vehicles"):
		var v := n as Vehicle
		if v and v.ai != null and not v.is_wrecked():
			tv = v
			break
	if tv:
		var ai: Node = tv.ai
		tv.take_hit(tv.damage.max_health * 0.8, player, "bullet")
		var out := false
		for f in 240:
			await physics_frame
			if not is_instance_valid(ai) or tv.ai == null:
				out = true
				break
		_check(out and tv.on_fire(), "the traffic driver stopped and ran from the burning car")
	else:
		print("SKIP no traffic car to set alight")

	# --- running slide ---------------------------------------------------------------------------
	var flat := _open_flat()
	for i in 600:
		if player.state in [Player.State.GROUND, Player.State.AIR] and not st.is_dead():
			break
		await physics_frame
	player.teleport(flat + Vector3.UP * 0.3, 0.0)
	await _frames(40)
	player.set("move_input", Vector2(0, 1))
	player.set("sprint_input", true)
	await _frames(60)
	var v0 := player.horizontal_speed()
	var p0 := player.global_position
	player.crouch_input = true
	await _frames(2)
	player.crouch_input = false
	await _frames(3)
	_check(player.state == Player.State.SLIDE, "crouch while running: a slide (state %s, %.1f m/s)" % [Player.State.keys()[player.state], v0])
	var slid := 0.0
	for f in 180:
		await physics_frame
		if player.state != Player.State.SLIDE:
			break
		slid = player.global_position.distance_to(p0)
	player.set("move_input", Vector2.ZERO)
	player.set("sprint_input", false)
	await _frames(20)
	_check(slid > 3.0 and player.state == Player.State.GROUND, "slid %.1f m and got up" % slid)

	# --- a car on its side, pushed back over -----------------------------------------------------
	player.teleport(flat + Vector3.UP * 0.3, 0.0)
	await _frames(20)
	var f := main.call("spawn_vehicle_near_player", "nakato_hilo") as Vehicle
	await _frames(30)
	# tipped past its balance point it stays over (nothing rights it any more)
	f.global_transform = Transform3D(Basis(f.global_basis.z, deg_to_rad(110.0)) * f.global_basis, f.global_position + Vector3.UP * 1.4)
	f.reset_physics_interpolation()
	await _frames(180)
	_check(f.is_overturned(), "tipped onto its side it stays there (up %.2f)" % f.global_basis.y.y)
	var sp := f.global_position + f.global_basis.y * 2.6
	sp.y = f.global_position.y
	player.teleport(sp + Vector3.UP * 0.3, 0.0)
	await _frames(60)
	var pb := main.find_child("Prompt", true, false) as PromptBox
	_check(player.interactable == f, "next to it: \"%s\" (interactable %s, state %s, dist %.1f, overturned %s)" % [pb.text(), player.interactable, Player.State.keys()[player.state], player.global_position.distance_to(f.global_position), f.is_overturned()])
	player.use_input = true
	await _frames(2)
	player.use_input = false
	await _frames(2)
	_check(player.state == Player.State.PUSH, "F: the player pushes (state %s)" % Player.State.keys()[player.state])
	await _frames(240)
	_check(f.global_basis.y.y > 0.9, "back on its wheels (up %.2f)" % f.global_basis.y.y)
	# and on its roof
	f.global_transform = Transform3D(Basis(f.global_basis.z, PI) * f.global_basis, f.global_position + Vector3.UP * 2.0)
	f.reset_physics_interpolation()
	await _frames(180)
	_check(f.is_overturned(), "dropped on its roof it stays there (up %.2f)" % f.global_basis.y.y)
	sp = f.global_position + f.global_basis.x * 2.6
	sp.y = f.global_position.y
	player.teleport(sp + Vector3.UP * 0.3, 0.0)
	await _frames(60)
	f.use(player)
	await _frames(240)
	_check(f.global_basis.y.y > 0.9 and not f.on_fire(), "off its roof too, and an empty car on its roof doesn't catch fire (up %.2f)" % f.global_basis.y.y)

	# --- people fight back ------------------------------------------------------------------------
	f.queue_free()
	st.set_weapon("fists")
	st.set_health(100.0)
	st.set_armor(0.0)
	player.teleport(flat + Vector3.UP * 0.3, 0.0)
	await _frames(60)
	var prng := RandomNumberGenerator.new()
	prng.seed = 11
	var tough := Pedestrian.create(prng)
	main.add_child(tough)
	var fwd := -player.model.global_basis.z
	tough.place_at(Transform3D(Basis.IDENTITY, player.global_position + fwd * 1.4), "stand")
	tough.temper = 0.8
	await _frames(10)
	st.god_mode = false
	var hp0 := st.health
	tough.take_hit(8.0, player, "jab")
	await _frames(70)
	_check(tough.mode == Pedestrian.Mode.FIGHT, "punched, a hot-head squares up (mode %s)" % Pedestrian.Mode.keys()[tough.mode])
	await _frames(240)
	_check(st.health < hp0 - 5.0, "and hits back (health %.0f -> %.0f)" % [hp0, st.health])
	st.god_mode = true
	# walk away: they follow, then let it go
	player.teleport(flat + Vector3(40, 0.3, 0), 0.0)
	await _frames(60)
	_check(tough.mode != Pedestrian.Mode.FIGHT, "out of reach they give up (mode %s)" % Pedestrian.Mode.keys()[tough.mode])
	tough.queue_free()
	var meek := Pedestrian.create(prng)
	main.add_child(meek)
	meek.place_at(Transform3D(Basis.IDENTITY, player.global_position + fwd * 1.4), "stand")
	meek.temper = 0.1
	await _frames(10)
	meek.take_hit(8.0, player, "jab")
	await _frames(70)
	_check(meek.mode != Pedestrian.Mode.FIGHT, "a meek one doesn't (mode %s)" % Pedestrian.Mode.keys()[meek.mode])
	meek.temper = 0.9
	st.give_weapon("pistol", 30)
	st.set_weapon("pistol")
	await _frames(10)
	_check(not meek.fights_back(player) or not player.gun.is_armed(), "nobody squares up to a gun (armed %s)" % player.gun.is_armed())
	meek.queue_free()
	st.set_weapon("fists")
	st.set_health(100.0)

	# --- throwables: the arc, aim assist, a high lob for grenades ----------------------------------
	player.teleport(flat + Vector3.UP * 0.3, 0.0)
	await _frames(60)
	st.give_weapon("rock", 5)               # one throwable at a time (same class): stone first
	st.set_weapon("rock")
	player.lock_input = true                 # aiming: the throwable is in the hand
	await _frames(20)
	player.camera_rig.pitch_node.rotation.x = deg_to_rad(6.0)
	await _frames(2)
	var rp: Dictionary = player.gun.throw_plan(0.5)
	var rock_top := _arc_top(player.gun.predict(rp.start, rp.vel)[0], rp.start.y)
	st.give_weapon("grenade", 5)
	st.set_weapon("grenade")
	await _frames(20)
	var gp: Dictionary = player.gun.throw_plan(0.5)
	var gren_top := _arc_top(player.gun.predict(gp.start, gp.vel)[0], gp.start.y)
	_check(gren_top > rock_top * 1.8, "a grenade is lobbed much higher than a stone (%.1f m vs %.1f m above the hand)" % [gren_top, rock_top])
	# a person 14 m ahead, a little off the aim
	var trng := RandomNumberGenerator.new()
	trng.seed = 3
	var mark := Pedestrian.create(trng)
	main.add_child(mark)
	var aim_fwd := -player.camera_rig.yaw_basis().z
	var aim_right := player.camera_rig.yaw_basis().x
	mark.place_at(Transform3D(Basis.IDENTITY, player.global_position + aim_fwd * 14.0 + aim_right * 1.0), "stand")
	await _frames(20)
	var cam3 := player.camera_rig.camera
	var to_mark := mark.global_position - cam3.global_position
	player.camera_rig.pitch_node.rotation.x = atan2(to_mark.y, Vector2(to_mark.x, to_mark.z).length())
	player.lock_input = true
	await _frames(10)
	var arc: MeshInstance3D = player.gun.get("_traj")
	_check(arc != null and arc.visible, "aiming a grenade shows its arc")
	gp = player.gun.throw_plan(0.0)
	_check(gp.target == mark, "aim assist locks on to the person near the aim (%s)" % gp.target)
	var land: Vector3 = player.gun.predict(gp.start, gp.vel)[1]
	var miss := Vector2(land.x - mark.global_position.x, land.z - mark.global_position.z).length()
	_check(miss < 1.5, "the predicted landing is at their feet (%.1f m off)" % miss)
	mark.set_physics_process(false)          # stands still for the real throw
	player.gun.call("_throw", 0.0)
	var g: Throwable = player.gun.last_thrown
	var landed := Vector3.INF
	for i in 240:
		await physics_frame
		if not is_instance_valid(g):
			break
		if g.linear_velocity.length() < 3.0 and i > 20:
			landed = g.global_position
			break
		landed = g.global_position
	var real_miss := Vector2(landed.x - mark.global_position.x, landed.z - mark.global_position.z).length()
	_check(real_miss < 2.5, "the grenade really lands by them (%.1f m off)" % real_miss)
	player.lock_input = false
	await _frames(200)                       # let it go off
	if is_instance_valid(mark):
		mark.queue_free()
	st.set_weapon("fists")
	st.set_health(100.0)

	# --- minimap blips ride the border ------------------------------------------------------------
	var mm := main.find_child("Minimap", true, false) as Minimap
	var ring_w: float = mm.call("_ring_width")
	var blip_d: float = 21.0 * float(mm.call("_blip_scale"))
	_check(blip_d > ring_w * 2.5 and blip_d < ring_w * 3.2, "a blip (%.0f px) is about three times as wide as the ring (%.0f px)" % [blip_d, ring_w])

	# --- hurt flash -----------------------------------------------------------------------------
	var flash := main.find_child("HurtFlash", true, false) as HurtFlash
	st.god_mode = false
	st.set_health(100.0)
	st.damage(20.0, "bullet")
	_check(flash != null and flash.flash > 0.3, "the screen edges flash red when hurt (%.2f)" % (flash.flash if flash else -1.0))
	st.god_mode = true

	print("v20: %d failures" % failures)
	quit(1 if failures else 0)


## A flat open spot: the gym islet's floor.
func _open_flat() -> Vector3:
	var map := MapData.new()
	map.load_dir("res://data/espargos")
	var isl := map.island("gym")
	var c: Vector2 = isl.center
	print("INFO gym islet radii ", isl.radii)
	return Vector3(c.x + 20.0, isl.plateau, c.y + 12.0)      # the open floor test_gym rolls on


## The ground (or roof) under p: teleports onto sloping ground land on it, not inside the hill.
func _ground(p: Vector3) -> Vector3:
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 60.0, p + Vector3.DOWN * 60.0, 1)
	var hit := player.get_world_3d().direct_space_state.intersect_ray(q)
	return hit.position if hit else p


func _arc_top(pts: PackedVector3Array, y0: float) -> float:
	var top := y0
	for p in pts:
		top = maxf(top, p.y)
	return top - y0


func _smoking(v: Vehicle) -> bool:
	var sm: CPUParticles3D = v.damage.get("_smoke")
	return sm != null and sm.emitting


func _can_enter(v: Vehicle) -> bool:
	return not v.is_wrecked()


func _enter(v: Vehicle) -> void:
	var spot := v.door_spot().origin
	player.teleport(spot + Vector3.UP * 0.3, 0.0)
	await _frames(45)
	player.use_input = true
	await _frames(2)
	player.use_input = false
	for f in 300:
		await physics_frame
		if player.state == Player.State.DRIVE:
			break


func _nearest_ped() -> Pedestrian:
	var best: Pedestrian = null
	var bd := INF
	for n in get_nodes_in_group("pedestrians"):
		var p := n as Pedestrian
		if p and not p is Police and not p.is_dead():
			var d := p.global_position.distance_to(player.global_position)
			if d < bd:
				bd = d
				best = p
	return best


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		failures += 1


func _frames(n: int) -> void:
	for i in n:
		await physics_frame
