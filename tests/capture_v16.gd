extends SceneTree
## v0.16 shots (needs a display): pickups with their neon rings, aiming over the shoulder with
## the crosshair and ammo HUD, every weapon in the hand, the muzzle flash, the weapon wheel,
## bullet holes, shooting a pedestrian (cash drop), a grenade going off, a molotov fire, and
## the grassy ground patches.
##   godot --display-driver x11 --disable-vsync --resolution 1600x900 --script res://tests/capture_v16.gd -- <out_dir>

var out_dir := "user://v16"
var main: Node3D
var player: Player
var cam: Camera3D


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
	cam.fov = 40.0
	main.add_child(cam)
	await _frames(90)
	var st := player.stats
	st.god_mode = true

	# 1. pickups near the start
	var near: Array = []
	for p in main.get_tree().get_nodes_in_group("pickups"):
		near.append(p)
	near.sort_custom(func(a: Node3D, b: Node3D) -> bool:
		return a.global_position.distance_to(player.global_position) < b.global_position.distance_to(player.global_position))
	for i in mini(3, near.size()):
		var pk: Node3D = near[i]
		_look(pk.global_position + Vector3(2.2, 1.6, 2.2), pk.global_position + Vector3.UP * 0.7)
		await _frames(10)
		await _shot("01_pickup_%d_%s" % [i, pk.get("kind")])
	cam.current = false

	# 2. aim the pistol over the shoulder (player camera, crosshair, ammo)
	for id: String in WeaponCatalog.ordered():
		if WeaponCatalog.is_held(id):
			st.give_weapon(id, int(WeaponCatalog.get_spec(id).pickup))
	st.set_weapon("pistol")
	player.lock_input = true
	await _frames(40)
	await _shot("02_aim_pistol")
	# side view of the hand
	for id in ["pistol", "smg", "assault_rifle", "lmg", "sniper", "grenade", "molotov", "bottle", "rock"]:
		st.set_weapon(id)
		await _frames(20)
		var f := -player.global_basis.z
		var r := player.global_basis.x
		var hand := player.global_position + Vector3.UP * 1.4
		_look(hand + r * -1.4 + f * 0.9 + Vector3.UP * 0.25, hand + f * 0.45)
		await _frames(4)
		await _shot("03_hand_%s" % id)
		cam.current = false
	# 3. fire: muzzle flash
	st.set_weapon("pistol")
	await _frames(10)
	player.attack_input = true
	await _frames(1)
	await _shot("04_fire_pistol")
	player.attack_input = false
	await _frames(20)
	st.set_weapon("assault_rifle")
	await _frames(10)
	player.attack_input = true
	await _frames(8)
	await _shot("05_fire_rifle")
	player.attack_input = false
	await _frames(10)
	# the weapon wheel
	var wheel: WeaponWheel = main.get_node("HUD/WeaponWheel")
	wheel.open_wheel()
	var ang := -PI * 0.5 + TAU * 5.0 / WeaponCatalog.ordered().size()
	wheel.point(Vector2(cos(ang), sin(ang)) * 100.0)
	for k in 12:
		await process_frame
	await _shot("05b_weapon_wheel")
	wheel.close_wheel(true)
	await _frames(10)

	# 4. a wall full of holes: aim at the nearest building wall
	var space := player.get_world_3d().direct_space_state
	var best_yaw := 0.0
	var best_d := 99.0
	for k in 24:
		var yaw := k * TAU / 24.0
		var d := Vector3(-sin(yaw), 0, -cos(yaw))
		var o := player.global_position + Vector3.UP * 1.4
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(o, o + d * 30.0, 1))
		if not hit.is_empty() and absf((hit.normal as Vector3).y) < 0.3 and o.distance_to(hit.position) < best_d and o.distance_to(hit.position) > 4.0:
			best_d = o.distance_to(hit.position)
			best_yaw = yaw
	player.camera_rig.yaw_node.rotation.y = best_yaw
	player.camera_rig.pitch_node.rotation.x = deg_to_rad(-2.0)
	await _frames(30)
	player.attack_input = true
	await _frames(40)
	player.attack_input = false
	await _frames(15)
	await _shot("06_wall_holes_aim")
	player.lock_input = false
	var wd := Vector3(-sin(best_yaw), 0, -cos(best_yaw))
	var wall := player.global_position + Vector3.UP * 1.4 + wd * best_d
	_look(wall - wd * 2.2 + Vector3.UP * 0.4, wall)
	await _frames(4)
	await _shot("07_wall_holes_close")
	cam.current = false

	# 5. shoot a pedestrian (the nearest one)
	await _frames(240)
	var ped: Pedestrian = null
	var pd := 1e9
	for n in main.get_tree().get_nodes_in_group("pedestrians"):
		var p := n as Pedestrian
		if p and not p.is_down() and p.mode != Pedestrian.Mode.DRIVE:
			var d := p.global_position.distance_to(player.global_position)
			if d < pd:
				pd = d
				ped = p
	if ped:
		var to := ped.global_position
		var dir := (player.global_position - to)
		dir.y = 0
		player.teleport(to + dir.normalized() * 7.0, 0.0)
		await _frames(20)
		st.set_weapon("pistol")
		player.lock_input = true
		for k in 60:
			var aim := ped.global_position + Vector3.UP * 1.2 - (player.global_position + Vector3.UP * 1.55)
			player.camera_rig.yaw_node.rotation.y = atan2(-aim.x, -aim.z)
			player.camera_rig.pitch_node.rotation.x = atan2(aim.y, Vector2(aim.x, aim.z).length())
			if k == 20:
				await _shot("08_ped_in_sights")
			player.attack_input = k > 22 and k % 12 < 2
			await _frames(1)
		player.attack_input = false
		await _frames(40)
		await _shot("09_ped_shot")
		player.lock_input = false
		await _frames(20)
		_look(ped.global_position + Vector3(2.5, 2.0, 2.5), ped.global_position)
		await _frames(4)
		await _shot("10_ped_down_cash")
		print("ped health ", ped.health, " dead ", ped.is_dead())
		await _frames(60)
		_look(ped.global_position + Vector3(2.5, 2.0, 2.5), ped.global_position)
		await _frames(4)
		await _shot("10b_cash_rings")
		cam.current = false

	# 6. a grenade among some people, a molotov fire
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	var fwd := -player.camera_rig.yaw_basis().z
	var spot := player.global_position + fwd * 10.0
	for k in 4:
		var pv := Pedestrian.create(rng)
		main.add_child(pv)
		pv.place_at(Transform3D(Basis(), spot + Vector3(k - 1.5, 0, (k % 2) * 1.0)), "stand")
	await _frames(20)
	Throwable.launch(main, "grenade", spot + Vector3.UP * 1.0, Vector3.ZERO, player)
	var side := player.camera_rig.yaw_basis().x
	_look(spot + side * 14.0 + Vector3.UP * 4.0, spot + Vector3.UP * 1.0)
	await _frames(int(3.0 * 60.0) + 6)
	await _shot("11_grenade_blast")
	await _frames(40)
	await _shot("12_grenade_after")
	var fire_at := player.global_position + fwd * 6.0 + player.camera_rig.yaw_basis().x * 3.0
	Throwable.launch(main, "molotov", fire_at + Vector3.UP * 2.0, Vector3.DOWN * 4.0, player)
	_look(fire_at + side * 9.0 + Vector3.UP * 3.0, fire_at)
	await _frames(70)
	await _shot("13_molotov_fire")
	_look(fire_at + Vector3(0, 2.5, 5.0), fire_at)
	await _frames(4)
	await _shot("14_fire_close")
	cam.current = false

	# 7. grassy ground patches: look down over open ground at the edge of town
	var map := MapData.new()
	map.load_dir("res://data/espargos")
	var gp := player.global_position
	for k in 400:
		var c := Vector2(gp.x, gp.z) + Vector2(cos(k * 2.4), sin(k * 2.4)) * (60.0 + k * 1.5)
		if map.road_clearance(c) > 30.0 and not map.inside_building(c, 10.0) and map.height_at(c.x, c.y) > map.sea_level + 6.0:
			var y := map.height_at(c.x, c.y)
			_look(Vector3(c.x, y + 45.0, c.y + 40.0), Vector3(c.x, y, c.y))
			await _frames(6)
			await _shot("15_grass_patches")
			_look(Vector3(c.x + 8.0, y + 3.0, c.y + 8.0), Vector3(c.x - 6.0, y, c.y - 6.0))
			await _frames(6)
			await _shot("16_grass_patches_low")
			break
	quit()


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
