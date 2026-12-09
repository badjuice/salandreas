extends SceneTree
## The v0.15 world:
##   islets: bigger and farther apart, the palm islet (no bridge), five bridges
##   teleport pads: nothing happens on stepping on one; the help box offers it; F sends you,
##     to clear ground even when something stands on the landing spot; each has its colour
##   the aquarium is open on top: climb onto its rim, drop in and climb back out
##   the radar dish turns; the booth glass breaks and comes back later, once you're away
##   the stadium car park with parked cars; vehicles out in the barren lands
##   ladders in safety yellow
##   godot --headless --script res://tests/test_world15.gd

var failures := 0
var main: Node3D
var player: Player
var map: MapData
var world: Node3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	map = MapData.new()
	map.load_dir("res://data/espargos")
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	player = main.get_node("Player")
	player.use_device_input = false
	world = main.get_node("World")
	await _frames(20)

	# --- islets and bridges -----------------------------------------------------------------
	var kinds := []
	for i in map.islands:
		kinds.append(i.kind)
	_check(kinds.has("palm"), "palm islet exists %s" % [kinds])
	_check(map.bridges.size() == 5, "five bridges (%d)" % map.bridges.size())
	var gym := map.island("gym")
	var museum := map.island("museum")
	_check((gym.center as Vector2).distance_to(museum.center) > 750.0, "gym and museum far apart (%.0f m)" % (gym.center as Vector2).distance_to(museum.center))
	var palm := map.island("palm")
	var bridged := false
	for b in map.bridges:
		for e: Vector3 in [b.a, b.b]:
			bridged = bridged or Vector2(e.x, e.z).distance_to(palm.center) < 40.0
	_check(not bridged, "no bridge to the palm islet")
	var chair: Node3D = world.find_child("LawnChair", true, false)
	_check(chair != null and Vector2(chair.global_position.x, chair.global_position.z).distance_to(palm.center) < 20.0, "lawn chair on the palm islet")

	# --- teleport pads --------------------------------------------------------------------------
	var pads := world.find_children("Pad_*", "Area3D", true, false)
	_check(pads.size() >= 9, "teleport pads (%d)" % pads.size())
	var colors := {}
	for p: TeleportPad in pads:
		colors[TeleportPad.color_of(p.dest).to_html()] = true
	_check(colors.size() == 5, "a colour per destination (%d)" % colors.size())
	var town_pad: TeleportPad = null
	for p: TeleportPad in pads:
		if p.get_parent().name == "TownPads" and p.dest == "zoo":
			town_pad = p
	_check(town_pad != null, "town has pads")
	if town_pad:
		player.teleport(town_pad.global_position + Vector3(0, -0.2, 0), 0.0)
		await _frames(40)
		var where := player.global_position
		_check(where.distance_to(town_pad.global_position) < 3.0, "standing on a pad does not teleport")
		_check(player.interactable == town_pad, "the pad offers itself")
		var box: PromptBox = main.get_node("HUD/Prompt")
		await _frames(2)
		_check(box.text().contains("teleport to the ZOO"), "help box: '%s'" % box.text())
		# block the landing spot with a crate
		var crate := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(1.5, 2.0, 1.5)
		cs.shape = bs
		crate.add_child(cs)
		crate.collision_layer = 8
		main.add_child(crate)
		crate.global_position = town_pad.target + Vector3(0, 1.0, 0)
		await _frames(3)
		await _press_use()
		await _frames(30)
		var d := Vector2(player.global_position.x - town_pad.target.x, player.global_position.z - town_pad.target.z).length()
		_check(d < 10.0, "F teleports to the zoo (%.1f m from the spot)" % d)
		_check(d > 0.8, "and not on top of what stands on the spot (%.1f m off)" % d)
		_check(player.global_position.y < town_pad.target.y + 1.5, "on the ground, not on the crate (y %.1f vs %.1f)" % [player.global_position.y, town_pad.target.y])
		crate.queue_free()

	# --- aquarium: climb up, drop in, climb back out ------------------------------------------
	var zoo := map.island("zoo")
	if not zoo.is_empty():
		var zh := map.island_flat_half(zoo)
		var floor_y := float(zoo.plateau) + 0.5
		var c := Vector2(zoo.center.x - zh.x + 8.0, zoo.center.y + zh.y - 6.0)
		var rim_y := floor_y + 2.6 + 0.12
		var outside := Vector3(c.x, float(zoo.plateau) + 0.3, c.y + 2.5 + 1.0 + 1.6)
		player.teleport(outside, 0.0)
		await _frames(30)
		var top := await _climb_towards(Vector3(0, 0, -1), rim_y)
		_check(top > rim_y - 0.3, "climbs onto the aquarium's rim from outside (highest %.2f, rim %.2f)" % [top, rim_y])
		_hold_world(Vector3(0, 0, -1))
		await _frames(50)
		_hold_world(Vector3.ZERO)
		await _frames(60)
		var p := player.global_position
		var inside := absf(p.x - c.x) < 5.0 and absf(p.z - c.y) < 2.5 and p.y < floor_y + 0.6
		_check(inside, "drops into the tank (at %s)" % p)
		if inside:
			player.teleport(Vector3(c.x, floor_y + 0.1, c.y), PI)     # from the middle of the tank, facing (and the camera behind) the south glass
			await _frames(30)
			top = await _climb_towards(Vector3(0, 0, 1), rim_y)
			_check(top > rim_y - 0.3, "climbs back up to the rim from inside (highest %.2f)" % top)
			_hold_world(Vector3(0, 0, 1))
			await _frames(70)
			_hold_world(Vector3.ZERO)
			await _frames(60)
			p = player.global_position
			_check(p.z > c.y + 2.6 and p.y < floor_y + 0.2, "and out of it again, outside the glass (at %s)" % p)
	else:
		_check(false, "zoo found")

	# --- radar dish -------------------------------------------------------------------------------
	var dish: Node3D = world.find_child("RadarDish", true, false)
	_check(dish != null, "radar dish on the mountain")
	if dish:
		player.teleport(dish.global_position + Vector3(20, 0, 20), 0.0)
		await _frames(10)
		var r0 := dish.rotation.y
		await _frames(60)
		_check(absf(dish.rotation.y - r0) > 0.1, "the dish turns (%.2f rad)" % absf(dish.rotation.y - r0))

	# --- booth glass ----------------------------------------------------------------------------
	var panes := []
	for n in world.find_children("Glass*", "StaticBody3D", true, false):
		if n is BreakableGlass:
			panes.append(n)
	_check(panes.size() >= 3, "breakable glass panes (%d)" % panes.size())
	if not panes.is_empty():
		var g: BreakableGlass = panes[0]
		var shape: CollisionShape3D = g.get_node("Shape")
		g.take_hit(10.0, player, "punch")
		await _frames(3)
		_check(g.broken and shape.disabled, "a punch breaks the glass")
		player.teleport(g.global_position + Vector3(0, 0, 2.0), 0.0)
		g._since = BreakableGlass.RESPAWN_AFTER + 1.0
		await _frames(10)
		_check(g.broken, "not back while you're next to it")
		player.teleport(g.global_position + Vector3(150, 30, 0), 0.0)
		await _frames(10)
		_check(not g.broken and not shape.disabled, "back once you're far away")

	# --- car park, spawns ------------------------------------------------------------------------
	var lot := StadiumBuilder.parking_lot(map)
	_check(not lot.is_empty() and lot.stalls.size() >= 20, "stadium car park (%d bays)" % (lot.stalls.size() if not lot.is_empty() else 0))
	var parked := 0
	if not lot.is_empty():
		for v: Vehicle in main.get("vehicles").get_children():
			if Geometry2D.is_point_in_polygon(Vector2(v.global_position.x, v.global_position.z), lot.poly):
				parked += 1
	_check(parked >= 2, "cars parked in it (%d)" % parked)

	# --- ladders ---------------------------------------------------------------------------------
	var lm := DevKit.ladder_material() as StandardMaterial3D
	_check(lm.albedo_color.r > 0.8 and lm.albedo_color.b < 0.3, "ladders in safety yellow")

	print("%s: %d failure(s)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)


func _press_use() -> void:
	player.use_input = true
	await _frames(3)
	player.use_input = false


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


## Walk at a wall, jump, keep pushing (grab, hang, climb up): the highest the feet got.
func _climb_towards(dir: Vector3, top: float) -> float:
	var best := -INF
	_hold_world(dir)
	await _frames(25)
	player.jump_input = true
	for i in 240:
		await _frames(1)
		# Space again every so often (a step first, then the glass; hanging: Space climbs up)
		if i % 30 == 0:
			player.jump_input = true
		elif i % 30 == 12:
			player.jump_input = false
		best = maxf(best, player.global_position.y)
		if player.state == Player.State.GROUND and player.global_position.y > top - 0.3:
			break
	player.jump_input = false
	_hold_world(Vector3.ZERO)
	await _frames(10)
	return best


func _hold_world(d: Vector3) -> void:
	if d == Vector3.ZERO:
		player.move_input = Vector2.ZERO
		return
	var b := player.camera_rig.yaw_basis()
	player.move_input = Vector2(d.dot(b.x), d.dot(-b.z))


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1
