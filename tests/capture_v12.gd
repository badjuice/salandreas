extends SceneTree
## v0.12 (needs a display): the merged map from above, hands on the quad and bike handlebars,
## the speedometer, the kick wind-up, the money odometer mid-roll, the museum model with its
## water and rim, the port boats and slipway, the stadium track corner, the Hilo bed sides and
## a 2 m climb in the gym.
##   godot --display-driver x11 --disable-vsync --resolution 1600x900 --script res://tests/capture_v12.gd -- <out_dir>

var out_dir := "user://v12"
var main: Node3D
var player: Player
var map: MapData
var cam: Camera3D


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run.call_deferred()


func _run() -> void:
	map = MapData.new()
	map.load_dir("res://data/espargos")
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	player = main.get_node("Player")
	player.use_device_input = false
	cam = Camera3D.new()
	cam.fov = 60.0
	cam.far = 4000.0
	main.add_child(cam)
	await _frames(60)

	# 1. the merged town from high up (west export on the left, the old one on the right)
	var mid := map.origin + map.size * 0.5
	player.teleport(Vector3(mid.x, map.height_at(mid.x, mid.y) + 1.0, mid.y), 0.0)
	await _frames(60)
	# the dust haze (bruma seca) hides everything from up here: off for this shot only
	var env: Environment = (main.find_children("*", "WorldEnvironment", true, false)[0] as WorldEnvironment).environment
	var fog := [env.fog_enabled, env.volumetric_fog_enabled]
	env.fog_enabled = false
	env.volumetric_fog_enabled = false
	_look(Vector3(mid.x, 620.0, mid.y + 520.0), Vector3(mid.x, 0.0, mid.y - 40.0))
	await _frames(20)
	await _shot("01_merged_map_aerial")
	env.fog_enabled = fog[0]
	env.volumetric_fog_enabled = fog[1]
	cam.current = false

	# 2. hands on the handlebars, from the side and the front
	for id in ["brutus_monstro", "ventania_450"]:
		var v := _nearest(id)
		player.teleport(v.door_spot().origin + Vector3.UP * 0.3, 0.0)
		await _frames(20)
		player.use_input = true
		await _frames(2)
		player.use_input = false
		await _frames(150)
		var b := v.global_basis
		var s := v.global_position + Vector3.UP * 1.2
		_look(s + b.x * 2.2 - b.z * 0.4 + Vector3.UP * 0.5, s - b.z * 0.3)
		await _frames(6)
		await _shot("02_%s_grips_side" % id)
		_look(s - b.z * 2.4 + Vector3.UP * 0.6, s)
		await _frames(6)
		await _shot("02_%s_grips_front" % id)
		cam.current = false
		# 3. speedometer: ride for a bit
		player.move_input = Vector2(0, 1)
		await _frames(110)
		await _shot("03_%s_speedometer" % id)
		player.move_input = Vector2.ZERO
		player.jump_input = true
		await _frames(150)
		player.jump_input = false
		player.use_input = true
		await _frames(2)
		player.use_input = false
		await _frames(120)

	# 4. kick: wind-up, chamber, snap (side view)
	var spawn: Marker3D = main.get_node("World/PlayerSpawn")
	player.teleport(spawn.global_position + Vector3.UP * 0.2, spawn.global_rotation.y)
	await _frames(40)
	player.lock_input = true
	await _frames(30)
	player.use_input = true
	await _frames(2)
	player.use_input = false
	var f0 := -player.model.global_basis.z
	var side := f0.cross(Vector3.UP).normalized()
	var c := player.global_position + Vector3.UP * 0.9
	_look(c + side * 3.2 + Vector3.UP * 0.2, c)
	var kicks := {14: "04a_kick_windup", 28: "04b_kick_chamber", 36: "04c_kick_snap"}
	for f in 40:
		await physics_frame
		if kicks.has(f):
			await _shot(kicks[f])
	await _frames(40)
	player.lock_input = false
	cam.current = false

	# 5. money odometer mid-roll
	await _frames(30)
	player.stats.add_money(1250)
	await _frames(8)
	await _shot("05_money_rolling")
	await _frames(120)
	await _shot("05b_money_done")

	# 6. museum: the town model, its water and the rim
	var mus := map.island("museum")
	var mc := Vector3((mus.center as Vector2).x, float(mus.plateau), (mus.center as Vector2).y)
	player.teleport(mc + Vector3.UP * 0.5, 0.0)
	await _frames(40)
	var h := map.island_flat_half(mus)
	var g := mc + Vector3(0, 0, (-h.y + 2.0 + 8.0 - 9.0) * 0.5)
	_look(g + Vector3(0.0, 9.0, 14.0), g + Vector3(0, 0.8, 0))
	await _frames(20)
	await _shot("06_museum_model")
	_look(g + Vector3(-6.0, 2.2, 6.0), g + Vector3(-2.0, 0.8, 0.0))
	await _frames(10)
	await _shot("06b_museum_water_rim")

	# 7. port: boats with hulls, the yard and the slipway
	var port: Dictionary = map.port
	var q: Vector2 = port.quay_mid
	var N: Vector2 = port.normal
	var T: Vector2 = port.tangent
	player.teleport(Vector3(q.x - N.x * 6.0, float(port.height) + 0.5, q.y - N.y * 6.0), 0.0)
	await _frames(40)
	var eye: Vector2 = q + N * 28.0 + T * 10.0
	var tgt: Vector2 = q - N * 6.0 + T * PortBuilder.YARD_U * 0.5
	_look(Vector3(eye.x, 14.0, eye.y), Vector3(tgt.x, 1.0, tgt.y))
	await _frames(20)
	await _shot("07_port")

	# 8. stadium: the track bend clear of the pitch corner
	for a in map.areas:
		if a.kind == "stadium":
			var poly: PackedVector2Array = a.polygon
			var cc := Vector2.ZERO
			for p in poly:
				cc += p
			cc /= poly.size()
			player.teleport(Vector3(cc.x, map.height_at(cc.x, cc.y) + 1.0, cc.y), 0.0)
			await _frames(60)
			var y := map.height_at(cc.x, cc.y)
			_look(Vector3(cc.x + 40.0, y + 45.0, cc.y + 40.0), Vector3(cc.x, y, cc.y))
			await _frames(20)
			await _shot("08_stadium")
			break

	# 9. the Hilo's bed sides
	var hilo := _nearest("nakato_hilo")
	player.teleport(hilo.global_position + hilo.global_basis.x * 10.0 + Vector3.UP * 0.3, 0.0)
	await _frames(40)
	var hb := hilo.global_basis
	var hc := hilo.global_position + Vector3.UP * 1.0
	_look(hc + hb.z * 5.0 - hb.x * 3.5 + Vector3.UP * 1.6, hc + hb.z * 1.0)
	await _frames(6)
	await _shot("09_hilo_bed")

	# 10. gym: climbing a 2 m block, mid-climb
	cam.current = false
	var gym := map.island("gym")
	var gc := Vector3((gym.center as Vector2).x, float(gym.plateau), (gym.center as Vector2).y)
	player.teleport(gc + Vector3.UP * 0.5, 0.0)
	await _frames(40)
	for m: Node in main.find_children("*", "Marker3D", true, false):
		if m.name == "ledge_2_50":
			var mk := m as Marker3D
			player.teleport(mk.global_position + Vector3.UP * 0.2, 0.0)
			await _frames(30)
			player.camera_rig.snap_behind(0.0)
			player.camera_rig.rotate_by(Vector2(0.7, 0.1))
			await _frames(10)
			player.move_input = Vector2(0, 1)
			await _frames(10)
			player.jump_input = true
			await _frames(3)
			player.jump_input = false
			for f in 60:
				await physics_frame
				if player.state == Player.State.CLIMB_UP and f > 6:
					await _shot("10_climb_2m50")
					break
			player.move_input = Vector2.ZERO
			break
	await _frames(60)
	print("done")
	quit()


func _nearest(id: String) -> Vehicle:
	var best: Vehicle = null
	for v: Vehicle in main.get("vehicles").get_children():
		if v.model_id == id and (best == null or v.global_position.distance_to(player.global_position) < best.global_position.distance_to(player.global_position)):
			best = v
	return best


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
