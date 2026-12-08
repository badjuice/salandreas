extends SceneTree
## v0.16.2 shots (needs a display): the shooting range islet (lanes, targets, poppers, crates,
## every weapon's pickup), the Vice City pickup glow (two blinking rings; one steady ring under
## cash). Checks: the town has a pad to the range and it lands there, every weapon has a
## pickup on the range and it comes back quickly, a bullet knocks a popper down and it stands
## back up, the rings blink on-off-on.
##   godot --display-driver x11 --disable-vsync --resolution 1600x900 --script res://tests/capture_v16d.gd -- <out_dir>

var out_dir := "user://v16d"
var main: Node3D
var player: Player
var cam: Camera3D
var fails := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	TrafficManager.in_scripts = true
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	player = main.get_node("Player")
	player.use_device_input = false
	main.get_node("HUD/Help").visible = false
	cam = Camera3D.new()
	cam.fov = 50.0
	main.add_child(cam)
	await _frames(120)
	player.stats.god_mode = true

	# the town's pad to the range
	var pad: TeleportPad = null
	for n in main.get_tree().get_nodes_in_group("teleport_pads"):
		if n is TeleportPad and (n as TeleportPad).dest == "range" and n.get_parent().name == "TownPads":
			pad = n
	if pad == null:
		for n in main.find_children("*", "TeleportPad", true, false):
			if (n as TeleportPad).dest == "range" and String(n.get_path()).contains("TownPads"):
				pad = n
	_check(pad != null, "the town has a pad to the shooting range")
	var rng: Node3D = main.find_child("ShootingRange", true, false)
	_check(rng != null, "the range is in the world")
	if pad == null or rng == null:
		quit(1)
		return
	pad.use(player)
	await _frames(30)
	var isl := _map_island()
	_check(Vector2(player.global_position.x, player.global_position.z).distance_to(isl) < 80.0,
		"the pad lands on the range islet (%.0f m from its centre)" % Vector2(player.global_position.x, player.global_position.z).distance_to(isl))

	# every weapon has a pickup there
	var here := {}
	for p: Pickup in main.get_tree().get_nodes_in_group("pickups"):
		if Vector2(p.global_position.x, p.global_position.z).distance_to(isl) < 80.0:
			here[p.kind] = p
	for id: String in WeaponCatalog.ordered():
		if WeaponCatalog.is_held(id):
			_check(here.has(id), "range pickup: %s" % id)
	_check(here.has("health") and here.has("armor"), "range pickups: health and armour")

	# overview from behind the firing line
	var c := Vector3(isl.x, player.global_position.y, isl.y)
	_look(c + Vector3(56, 9, 4), c + Vector3(0, 0, 4))
	await _frames(10)
	await _shot("01_range_overview")
	_look(c + Vector3(40, 3.2, -14), c + Vector3(30, 0.5, 6))
	await _frames(5)
	await _shot("02_range_pickups")

	# the glow: close up on a weapon pickup in both blink phases, and cash with one ring
	var gp: Pickup = here.get("smg")
	var cash := Pickup.drop_cash(main, gp.global_position + Vector3(-3.0, 0.5, 0), 250)
	await _frames(10)
	var seen := {}
	for i in 140:
		await _frames(1)
		var key := "%s%s" % [int((gp.get_node("Ring0") as Node3D).visible), int((gp.get_node("Ring1") as Node3D).visible)]
		seen[key] = true
	_check(seen.size() >= 3, "the two rings come and go in turn (states seen %s)" % str(seen.keys()))
	_check(cash.get_node_or_null("Ring1") == null and (cash.get_node("Ring0") as Node3D).visible, "cash: one steady ring")
	var bt := Pickup.BLINK
	_check(Pickup.ring_on(0, bt * 0.1) and not Pickup.ring_on(1, bt * 0.1) and Pickup.ring_on(1, bt * 0.5)
		and not Pickup.ring_on(0, bt * 0.7) and Pickup.ring_level(0, bt * 0.6) > 0.2 and Pickup.ring_level(0, bt * 0.6) < 0.8,
		"rings take turns")
	var from := gp.global_position + Vector3(2.6, 2.2, 2.6)
	_look(from, gp.global_position.lerp(cash.global_position, 0.4) + Vector3.UP * 0.3)
	cam.fov = 60.0
	for want in [true, false]:
		var guard := 0
		while Pickup.ring_on(0, gp._t) != want and guard < 200:
			await process_frame
			guard += 1
		await _shot("03_glow_%s" % ("on" if want else "off"))
	cam.fov = 50.0

	# take the assault rifle: it comes back in a few seconds
	var ar: Pickup = here.get("assault_rifle")
	player.teleport(ar.global_position + Vector3(0, 0.3, 0), PI / 2.0)
	await _frames(20)
	_check(player.stats.has_weapon("assault_rifle"), "walking over the range pickup gives the gun")
	_check(not ar.is_available(), "the pickup is taken")
	player.teleport(ar.global_position + Vector3(-3, 0.3, 0), PI / 2.0)
	await _frames(int(RangeBuilder.PICKUP_RESPAWN * 60) + 20)
	_check(ar.is_available(), "range pickups come back after %.0f s" % RangeBuilder.PICKUP_RESPAWN)

	# shoot the 10 m popper of lane 1
	var pop: RangePopper = rng.get_node("Popper_1")
	player.teleport(Vector3(pop.global_position.x + 10.6, pop.global_position.y + 0.3, pop.global_position.z), PI / 2.0)
	player.stats.give_weapon("pistol", 60)
	player.stats.set_weapon("pistol")
	await _frames(40)
	player.lock_input = true
	var knocked := false
	for k in 200:
		var aim := pop.global_position + Vector3.UP * 0.95 - player.camera_rig.camera.global_position
		player.camera_rig.yaw_node.rotation.y = atan2(-aim.x, -aim.z)
		player.camera_rig.pitch_node.rotation.x = atan2(aim.y, Vector2(aim.x, aim.z).length())
		player.attack_input = k > 30 and k % 16 < 2
		await _frames(1)
		if pop.down:
			knocked = true
			break
	player.attack_input = false
	_check(knocked, "a bullet knocks the popper down")
	await _frames(14)
	cam.current = false
	await _shot("04_popper_down")
	player.lock_input = false
	await _frames(int(RangePopper.UP_AFTER * 60) + 40)
	_check(not pop.down, "the popper stands back up")

	# a grenade into the crates
	var crate: RigidBody3D = rng.get_node("Crates").get_child(0)
	var c0 := crate.global_position
	Explosion.explode(main, c0 + Vector3(1.2, 0.2, 0.5), 6.0, 0.0, player)
	await _frames(90)
	_check(crate.global_position.distance_to(c0) > 0.5, "a blast scatters the crates (%.1f m)" % crate.global_position.distance_to(c0))
	_look(c0 + Vector3(9, 4, 6), c0)
	await _frames(2)
	await _shot("05_crates")
	print("fails=", fails)
	quit(1 if fails > 0 else 0)


func _map_island() -> Vector2:
	var m := MapData.new()
	m.load_dir("res://data/espargos")
	return m.island("range").center


func _check(ok: bool, what: String) -> void:
	print("[%s] %s" % ["ok" if ok else "FAIL", what])
	if not ok:
		fails += 1


func _look(from: Vector3, at: Vector3) -> void:
	cam.current = true
	cam.look_at_from_position(from, at)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png(out_dir.path_join(name + ".png"))
	print("[shot] ", name)
