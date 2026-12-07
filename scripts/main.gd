extends Node3D
## Game entry point: puts the player on the spawn marker baked into the world and runs the HUD
## (help line, debug line, breath bar) and the underwater look (blue fog and tint when the
## camera is below the sea surface).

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
@onready var help: Label = $HUD/Help
@onready var debug_label: Label = $HUD/Debug
@onready var env: Environment = $WorldEnvironment.environment

var sea_level := 0.0
var _underwater := false
var _fog := {}
var _tint: ColorRect
var _breath: ProgressBar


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
	_breath = ProgressBar.new()
	_breath.max_value = player.max_oxygen
	_breath.show_percentage = false
	_breath.custom_minimum_size = Vector2(220, 12)
	_breath.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_breath.position = Vector2(-110, -60)
	_breath.modulate = Color(0.6, 0.9, 1.0)
	_breath.visible = false
	$HUD.add_child(_breath)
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
		debug_label.visible = help.visible


func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	var under := cam != null and cam.global_position.y < sea_level - 0.05
	if under != _underwater:
		_underwater = under
		_tint.visible = under
		env.fog_mode = Environment.FOG_MODE_EXPONENTIAL if under else Environment.FOG_MODE_DEPTH
		env.fog_light_color = UNDERWATER_FOG if under else _fog.color
		env.fog_density = UNDERWATER_FOG_DENSITY if under else _fog.density
		env.fog_sky_affect = 1.0 if under else _fog.sky
	_breath.visible = player.oxygen < player.max_oxygen - 0.05
	_breath.value = player.oxygen
	if debug_label.visible:
		var p := player.global_position
		debug_label.text = "v%s   %d fps   pos %.0f, %.1f, %.0f   speed %.1f m/s   %s" % [
			ProjectSettings.get_setting("application/config/version", "?"), Engine.get_frames_per_second(), p.x, p.y, p.z, player.horizontal_speed(), Player.State.keys()[player.state]]


## Camera far plane and the end of the depth fog together (the dev menu's Render distance).
func set_view_distance(d: float) -> void:
	env.fog_depth_end = d * 0.96
	if player.camera_rig:
		player.camera_rig.camera.far = d
