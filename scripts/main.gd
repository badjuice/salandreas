extends Node3D
## Game entry point: puts the player on the spawn marker baked into the world, builds the HUD
## (GTA-style money/health/armour/O2/wanted block, controls on the left, stats on the right,
## WASTED screen) and runs the underwater look (blue fog and tint when the camera is below
## the sea surface).

const UNDERWATER_FOG := Color(0.06, 0.32, 0.42)
const UNDERWATER_FOG_DENSITY := 0.07
## How far the camera draws. Depth fog thickens from FOG_BEGIN and is opaque just before this
## distance, so whatever the far plane cuts off is already hidden in the haze (no popping).
## Shorter is faster; the haze also makes the town read bigger than it is. The look is the
## dry-season Saharan dust haze of Cape Verde (bruma seca): warm beige, low contrast far off.
const VIEW_DISTANCE := 520.0
const FOG_BEGIN := 30.0

@onready var world: Node3D = $World
@onready var player: Player = $Player
@onready var env: Environment = $WorldEnvironment.environment

var sea_level := 0.0
var _underwater := false
var _fog := {}
var _tint: ColorRect
var hud: GameHud
var help: HelpPanel
var stats_panel: StatsPanel
var wasted: WastedScreen
var _map: MapData
var vehicles: Node3D
var traffic: TrafficManager
var wanted: Wanted
var _spawns: Array[Marker3D] = []
var _respawn_check := 0.0
var _ocean_check := 0.0


func _ready() -> void:
	sea_level = float(world.get_meta("sea_level", 0.0))
	player.water_level = sea_level
	var spawn := world.get_node_or_null("PlayerSpawn") as Marker3D
	if spawn:
		player.teleport(spawn.global_position + Vector3.UP * 0.2, spawn.global_rotation.y)
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_begin = FOG_BEGIN
	set_view_distance(VIEW_DISTANCE)
	_fog = {"color": env.fog_light_color, "density": env.fog_density, "sky": env.fog_sky_affect}
	_tint = ColorRect.new()
	_tint.color = Color(0.05, 0.35, 0.45, 0.28)
	_tint.set_anchors_preset(Control.PRESET_FULL_RECT)
	_tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tint.visible = false
	$HUD.add_child(_tint)
	$HUD.move_child(_tint, 0)
	hud = GameHud.new()
	hud.name = "GameHud"
	hud.setup(player)
	$HUD.add_child(hud)
	help = HelpPanel.new()
	help.name = "Help"
	help.setup(player)
	$HUD.add_child(help)
	stats_panel = StatsPanel.new()
	stats_panel.name = "Stats"
	stats_panel.setup(player, world.get_node_or_null("LocationInfo"))
	$HUD.add_child(stats_panel)
	var speedo := Speedometer.new()
	speedo.name = "Speedometer"
	speedo.setup(player)
	$HUD.add_child(speedo)
	var prompt := PromptBox.new()
	prompt.name = "Prompt"
	prompt.setup(player)
	$HUD.add_child(prompt)
	var hurt := HurtFlash.new()
	hurt.name = "HurtFlash"
	hurt.setup(player)
	$HUD.add_child(hurt)
	var cross := Crosshair.new()
	cross.name = "Crosshair"
	cross.setup(player)
	$HUD.add_child(cross)
	var wstats := WeaponStats.new()
	wstats.name = "WeaponStats"
	wstats.setup(player, $HUD.get_node_or_null("Location") as Control)
	$HUD.add_child(wstats)
	var wheel := WeaponWheel.new()
	wheel.name = "WeaponWheel"
	wheel.setup(player)
	$HUD.add_child(wheel)
	wasted = WastedScreen.new()
	wasted.name = "Wasted"
	$HUD.add_child(wasted)
	player.stats.died.connect(_on_player_died)
	_spawn_vehicles()
	_spawn_pickups()
	traffic = TrafficManager.new()
	traffic.name = "Traffic"
	add_child(traffic)
	traffic.setup(world, player, vehicles, sea_level)
	wanted = Wanted.new()
	wanted.name = "Wanted"
	add_child(wanted)
	wanted.setup(player, traffic)
	wanted.busted.connect(_on_busted)
	player.vehicle_entered.connect(func(v: Vehicle) -> void:
		var loc := get_node_or_null("HUD/Location")
		if loc:
			loc.call("show_vehicle", v.title()))
	var dev := DevMenu.new()
	dev.name = "DevMenu"
	dev.setup(self)
	add_child(dev)
	var big := BigMap.new()
	big.name = "BigMap"
	big.setup(self)
	add_child(big)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_help"):
		help.visible = not help.visible
		stats_panel.visible = help.visible


# ------------------------------------------------------------------ pickups --

## Guns, hearts and armour at the world's pickup markers (they come back after a while).
func _spawn_pickups() -> void:
	var root := world.get_node_or_null("PickupSpawns")
	if root == null:
		return
	var holder := Node3D.new()
	holder.name = "Pickups"
	add_child(holder)
	for mk: Marker3D in root.get_children():
		var p := Pickup.make(String(mk.get_meta("kind", "pistol")), 0, float(mk.get_meta("respawn", 45.0)))
		p.position = mk.global_position
		holder.add_child(p)


# ----------------------------------------------------------------- vehicles --

## The parked vehicles from the world's spawn markers (fixed spots, fixed colours).
func _spawn_vehicles() -> void:
	vehicles = Node3D.new()
	vehicles.name = "Vehicles"
	add_child(vehicles)
	Vehicle.info = world.get_node_or_null("LocationInfo") as LocationInfo
	Vehicle.focus = player
	var root := world.get_node_or_null("VehicleSpawns")
	if root == null:
		return
	for mk: Marker3D in root.get_children():
		_spawns.append(mk)
		_spawn_at(mk)


func _spawn_at(mk: Marker3D) -> Vehicle:
	var id := String(mk.get_meta("model", ""))
	var path := VehicleCatalog.scene_path(id)
	if not ResourceLoader.exists(path):
		return null
	var v: Vehicle = (load(path) as PackedScene).instantiate()
	v.paint = mk.get_meta("color", Color.WHITE)
	v.sea_level = sea_level
	v.set_meta("spawn", mk)
	v.add_to_group("vehicles", true)
	vehicles.add_child(v)
	v.global_transform = Transform3D(Basis(Vector3.UP, mk.global_rotation.y), mk.global_position + Vector3.UP * 0.05)
	v.reset_physics_interpolation()
	return v


## Dev menu cheat: a vehicle 6 m in front of the player, facing the same way.
func spawn_vehicle_near_player(id: String) -> Vehicle:
	var path := VehicleCatalog.scene_path(id)
	if not ResourceLoader.exists(path) or player.in_vehicle():
		return null
	var yaw := player.model.global_rotation.y
	var fwd := Vector3(-sin(yaw), 0, -cos(yaw))
	var at := player.global_position + fwd * 6.0 + Vector3.UP * 0.6
	var v: Vehicle = (load(path) as PackedScene).instantiate()
	var colors: Array = VehicleCatalog.spec(id).colors
	v.paint = colors[randi() % colors.size()]
	v.sea_level = sea_level
	v.add_to_group("vehicles", true)
	vehicles.add_child(v)
	v.global_transform = Transform3D(Basis(Vector3.UP, yaw), at)
	v.reset_physics_interpolation()
	return v


## GTA: a wrecked or moved vehicle goes back to its spot once nobody is looking (player far
## from both).
func _respawn_vehicles() -> void:
	for v in vehicles.get_children():
		var veh := v as Vehicle
		if veh == null or veh.driver != null or veh == player.vehicle:
			continue
		if not veh.has_meta("spawn"):
			continue
		var mk: Marker3D = veh.get_meta("spawn")
		var moved := veh.global_position.distance_to(mk.global_position) > 3.0
		if not (moved or veh.engine_dead):
			continue
		var far := 170.0
		if player.global_position.distance_to(veh.global_position) > far and player.global_position.distance_to(mk.global_position) > far:
			veh.queue_free()
			_spawn_at(mk)


func _process(delta: float) -> void:
	SeaWaves.tick(delta)
	# brought back some other way (dev menu, a script) mid-WASTED: no hospital trip after all
	if wasted and wasted.visible and wasted.word == "wasted" and not wasted.is_respawning() and not player.stats.is_dead():
		wasted.cancel()
	_respawn_check -= delta
	if _respawn_check <= 0.0 and vehicles:
		_respawn_check = 2.0
		_respawn_vehicles()
	_ocean_check -= delta
	if _ocean_check <= 0.0:
		_ocean_check = 0.15
		_update_water()
	var cam := get_viewport().get_camera_3d()
	var under := cam != null and cam.global_position.y < sea_level - 0.05 \
		and (_map == null or _map.is_ocean(Vector2(cam.global_position.x, cam.global_position.z)))
	if under != _underwater:
		_underwater = under
		_tint.visible = under
		env.fog_mode = Environment.FOG_MODE_EXPONENTIAL if under else Environment.FOG_MODE_DEPTH
		env.fog_light_color = UNDERWATER_FOG if under else _fog.color
		env.fog_density = UNDERWATER_FOG_DENSITY if under else _fog.density
		env.fog_sky_affect = 1.0 if under else _fog.sky


## The sea is only where the open sea reaches: the Pedra de Lume crater floor and the salt pans lie
## below the sea level but are dry ground (no swimming, no drowned engines there).
func _update_water() -> void:
	if _map == null:
		_map = MapData.shared()
	var pp := player.global_position
	player.has_water = _map.is_ocean(Vector2(pp.x, pp.z))
	if vehicles == null:
		return
	for v in vehicles.get_children():
		if v is Vehicle and (v as Vehicle).global_position.distance_to(pp) < 250.0:
			var vp := (v as Vehicle).global_position
			(v as Vehicle).sea_level = sea_level if _map.is_ocean(Vector2(vp.x, vp.z)) else -1000.0


## Camera far plane and the end of the depth fog together (the dev menu's Render distance).
func set_view_distance(d: float) -> void:
	env.fog_depth_end = d * 0.96
	if player.camera_rig:
		player.camera_rig.camera.far = d


# ------------------------------------------------------------------- WASTED --

func _on_player_died() -> void:
	await get_tree().create_timer(0.6 * Engine.time_scale).timeout
	if player.stats.is_dead():
		wasted.play(_respawn_at_hospital)



## GTA BUSTED: the cuffs go on, the screen greys out, and you're let go outside the police
## station without your weapons and a fine lighter.
func _on_busted() -> void:
	player.input_enabled = false
	wasted.play(_release_from_police, "busted")


func _release_from_police() -> void:
	var at := building_spawn("police")
	player.stats.set_money(player.stats.money - PlayerStats.hospital_bill(player.stats.money))
	player.stats.clear_weapons()
	player.teleport(at.origin, at.basis.get_euler().y)
	player.input_enabled = true
	wanted.cleared()


## GTA: you wake up outside the hospital, a bit poorer.
func _respawn_at_hospital() -> void:
	var at := hospital_spawn()
	player.respawn(at.origin, at.basis.get_euler().y)


## Standing spot on the street in front of the hospital (or the spawn marker if there is none).
func hospital_spawn() -> Transform3D:
	return building_spawn("hospital")


## Standing spot on the street in front of a building of this kind (hospital, police...).
func building_spawn(kind: String) -> Transform3D:
	if _map == null:
		_map = MapData.shared()
	for b in _map.buildings:
		if b.kind != kind:
			continue
		var c: Vector2 = b.center
		var out := Vector2.ZERO
		var front: Variant = b.get("front")
		if front is Dictionary:
			c = front.pos
			out = (front.normal as Vector2).normalized()
		var p := c + out * 4.0
		var pos := Vector3(p.x, _map.height_at(p.x, p.y) + 0.4, p.y)
		var yaw := atan2(-out.x, -out.y) if out != Vector2.ZERO else 0.0
		return Transform3D(Basis(Vector3.UP, yaw), pos)
	var sp := world.get_node_or_null("PlayerSpawn") as Marker3D
	return Transform3D(Basis(Vector3.UP, sp.global_rotation.y), sp.global_position + Vector3.UP * 0.3) if sp else Transform3D()
