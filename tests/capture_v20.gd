extends SceneTree
## Screenshots for v0.20: a car going from white smoke to black smoke to fire, the explosion
## frame by frame, the burning wreck, a grenade blast, a molotov fire, the Boca Bedj models and
## in the hand (with the powder smoke), the slimmer weapon wheel, the red hurt flash.
##   godot --display-driver x11 --resolution 1600x900 --script res://tests/capture_v20.gd -- <outdir>

var main: Node3D
var player: Player
var cam: Camera3D
var out_dir := "user://captures"


func _initialize() -> void:
	TrafficManager.in_scripts = true
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run.call_deferred()


func _run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	player = main.get_node("Player")
	player.use_device_input = false
	cam = Camera3D.new()
	cam.fov = 60.0
	main.add_child(cam)
	await _frames(120)
	var st := player.stats
	st.god_mode = true
	(main.get_node("Wanted") as Node).set_physics_process(false)
	for n in ["Help", "Stats"]:
		var ui := main.get_node("HUD").find_child(n, true, false) as CanvasItem
		if ui:
			ui.visible = false

	if OS.get_environment("ONLY") == "throw":
		await _throw_shots(st)
		quit()
		return

	# --- the weapon wheel with everything --------------------------------------------------------
	for id: String in WeaponCatalog.ordered():
		if id in ["fists", "pistol"]:
			continue
		st.give_weapon(id, 30)
	st.set_weapon("boca_bedj_shotgun")
	await _frames(20)
	var wheel: WeaponWheel = main.find_child("WeaponWheel", true, false)
	wheel.open_wheel()
	wheel.point(WeaponWheel.slot_direction("shotgun") * 80.0)
	for i in 20:
		await process_frame
	await _shot("v20_wheel")
	wheel.close_wheel(false)
	await _frames(20)

	# --- the Boca Bedj in the hand, firing -------------------------------------------------------
	for id in ["boca_bedj_pistol", "boca_bedj_shotgun"]:
		st.set_weapon(id)
		player.lock_input = true
		await _frames(40)
		await _shot("v20_%s_aim" % id)
		player.gun._fire(WeaponCatalog.get_spec(id))
		await _frames(4)
		await _shot("v20_%s_fired" % id)
		await _frames(60)
		player.lock_input = false
		await _frames(20)

	# --- the models close up ---------------------------------------------------------------------
	var stand := Node3D.new()
	main.add_child(stand)
	var base := player.global_position + Vector3.UP * 30.0
	stand.global_position = base
	var p1 := WeaponModel.build("boca_bedj_pistol")
	var p2 := WeaponModel.build("boca_bedj_shotgun")
	stand.add_child(p1)
	stand.add_child(p2)
	p1.position = Vector3(-0.32, 0.12, 0)
	p2.position = Vector3(0.12, -0.08, 0)
	p1.rotation.y = PI * 0.5
	p2.rotation.y = PI * 0.5
	p1.scale = Vector3.ONE * 1.6
	var light := OmniLight3D.new()
	stand.add_child(light)
	light.position = Vector3(0.3, 0.6, 0.8)
	light.light_energy = 2.0
	_look(base + Vector3(0, 0.1, 0.95), base)
	await _frames(20)
	await _shot("v20_boca_models")
	stand.queue_free()
	cam.current = false

	# --- a car: smoke, fire, the bang ------------------------------------------------------------
	st.set_weapon("fists")
	var car := main.call("spawn_vehicle_near_player", "nakato_hilo") as Vehicle
	await _frames(60)
	var c := car.global_position
	var side := car.global_basis.x
	player.teleport(c - car.global_basis.z * 40.0 + Vector3.UP * 0.5, 0.0)
	var eye := c + side * 11.0 - car.global_basis.z * 4.0 + Vector3.UP * 3.0
	_look(eye, c + Vector3.UP * 1.0)
	car.take_hit(400.0, null, "bullet")
	await _frames(100)
	await _shot("v20_car_white_smoke")
	car.take_hit(250.0, null, "bullet")
	await _frames(100)
	await _shot("v20_car_black_smoke")
	car.take_hit(120.0, null, "bullet")
	await _frames(150)
	await _shot("v20_car_burning")
	var gone := [false]
	car.damage.exploded.connect(func() -> void: gone[0] = true)
	while not gone[0]:
		await physics_frame
	var t := 0
	for at: int in [2, 8, 20, 45, 90, 200]:
		await _frames(at - t)
		t = at
		_look(eye + side * 4.0 + Vector3.UP * 2.0, c + Vector3.UP * 2.0)
		await _shot("v20_explosion_%03d" % at)
	await _frames(300)
	_look(eye, car.global_position + Vector3.UP * 0.6)
	await _shot("v20_wreck")

	# --- a grenade on open ground ----------------------------------------------------------------
	var g := c + car.global_basis.z * 16.0 + side * 1.0
	var r := main.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(g + Vector3.UP * 20.0, g + Vector3.DOWN * 20.0, 1))
	if not r.is_empty():
		g = r.position
	var geye := g + side * 13.0 + car.global_basis.z * 3.0 + Vector3.UP * 4.0
	_look(geye, g + Vector3.UP * 1.5)
	await _frames(10)
	Explosion.explode(main, g + Vector3.UP * 0.2, 7.0, 150.0, player)
	t = 0
	for at: int in [3, 12, 40, 120]:
		await _frames(at - t)
		t = at
		await _shot("v20_grenade_%03d" % at)

	# --- a molotov fire --------------------------------------------------------------------------
	var m := g + car.global_basis.z * 9.0
	r = main.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(m + Vector3.UP * 20.0, m + Vector3.DOWN * 20.0, 1))
	if not r.is_empty():
		m = r.position
	FirePatch.ignite(main, m, 3.2, 6.0, 9.0, player)
	_look(m + side * 6.0 + Vector3.UP * 2.2, m + Vector3.UP * 0.6)
	await _frames(90)
	await _shot("v20_molotov_fire")

	# --- the running slide and pushing a car back over (the gym floor) ---------------------------
	cam.current = false
	var map := MapData.new()
	map.load_dir("res://data/espargos")
	var isl := map.island("gym")
	var gc: Vector2 = isl.center
	var flat := Vector3(gc.x + 20.0, isl.plateau, gc.y + 12.0)
	st.set_weapon("fists")
	player.teleport(flat + Vector3.UP * 0.3, 0.0)
	await _frames(60)
	player.move_input = Vector2(0, 1)
	player.sprint_input = true
	await _frames(60)
	player.crouch_input = true
	await _frames(2)
	player.crouch_input = false
	await _frames(12)
	var pp := player.global_position
	var pf := -player.model.global_basis.z
	_look(pp + pf * 4.0 + player.model.global_basis.x * 2.5 + Vector3.UP * 1.2, pp + Vector3.UP * 0.5)
	await _shot("v20_slide")
	player.move_input = Vector2.ZERO
	player.sprint_input = false
	await _frames(90)
	cam.current = false
	var car2 := main.call("spawn_vehicle_near_player", "nakato_hilo") as Vehicle
	await _frames(30)
	car2.global_transform = Transform3D(Basis(car2.global_basis.z, deg_to_rad(110.0)) * car2.global_basis, car2.global_position + Vector3.UP * 1.4)
	car2.reset_physics_interpolation()
	await _frames(180)
	var sp := car2.global_position + car2.global_basis.y * 2.6
	sp.y = car2.global_position.y
	player.teleport(sp + Vector3.UP * 0.3, 0.0)
	await _frames(60)
	await _shot("v20_flip_prompt")
	player.use_input = true
	await _frames(2)
	player.use_input = false
	var side2 := (car2.global_position - player.global_position).cross(Vector3.UP).normalized()
	var mid := (car2.global_position + player.global_position) * 0.5
	_look(mid + side2 * 6.0 + Vector3.UP * 2.0, mid + Vector3.UP * 0.8)
	await _frames(30)
	await _shot("v20_flip_push")
	await _frames(40)
	await _shot("v20_flip_push2")
	await _frames(150)
	await _shot("v20_flip_done")
	cam.current = false

	# --- a pedestrian punching back (game camera: the minimap shows too) -------------------------
	car2.queue_free()
	st.god_mode = true
	var prng := RandomNumberGenerator.new()
	prng.seed = 11
	var tough := Pedestrian.create(prng)
	main.add_child(tough)
	var fw := -player.camera_rig.yaw_basis().z
	tough.place_at(Transform3D(Basis.IDENTITY, player.global_position + fw * 2.0), "stand")
	tough.temper = 0.85
	await _frames(10)
	tough.take_hit(8.0, player, "jab")
	for i in 300:
		await _frames(1)
		if tough.get("_swing_t") > 0.2:
			break
	await _shot("v20_fight_back")
	tough.queue_free()

	# --- the hurt flash --------------------------------------------------------------------------
	cam.current = false
	player.teleport(player.global_position, 0.0)
	await _frames(30)
	st.god_mode = false
	st.set_health(100.0)
	st.damage(30.0, "bullet")
	await _frames(3)
	await _shot("v20_hurt_flash")
	st.god_mode = true
	quit()


## The throw arc: a stone (flat), a grenade (lobbed), and a grenade locked on to a person.
func _throw_shots(st: PlayerStats) -> void:
	cam.current = false
	player.lock_input = true
	player.camera_rig.pitch_node.rotation.x = deg_to_rad(4.0)
	st.give_weapon("rock", 5)
	st.set_weapon("rock")
	await _frames(40)
	await _shot("v20_throw_stone")
	st.give_weapon("grenade", 5)
	st.set_weapon("grenade")
	await _frames(40)
	await _shot("v20_throw_grenade")
	var prng := RandomNumberGenerator.new()
	prng.seed = 5
	var mark := Pedestrian.create(prng)
	main.add_child(mark)
	var fw := -player.camera_rig.yaw_basis().z
	mark.place_at(Transform3D(Basis.IDENTITY, player.global_position + fw * 13.0 + player.camera_rig.yaw_basis().x * 1.2), "stand")
	mark.set_physics_process(false)
	await _frames(10)
	var to := mark.global_position - player.camera_rig.camera.global_position
	player.camera_rig.pitch_node.rotation.x = atan2(to.y, Vector2(to.x, to.z).length()) + deg_to_rad(3.0)
	await _frames(20)
	await _shot("v20_throw_locked")
	player.lock_input = false


func _look(from: Vector3, at: Vector3) -> void:
	cam.current = true
	cam.look_at_from_position(from, at)


func _frames(n: int) -> void:
	for i in maxi(0, n):
		await physics_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png(out_dir.path_join(name + ".png"))
	print("[shot] ", name)
