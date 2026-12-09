class_name Minimap
extends Control
## GTA-style round minimap. A top-down orthographic camera in a SubViewport renders only the
## flat minimap geometry (render layer 20) baked into the world. The map turns with the
## player's camera, so "up" on the minimap is the direction the camera looks; the player
## arrow in the centre shows which way the character faces.
## Blips (police, hospital, fire station, stadium) come from Marker3D nodes in the "map_blip"
## group; out-of-range blips ride on the border ring, like in GTA, about three times as wide as the ring
## is thick.

const LAYER := 1 << 19
const CAMERA_HEIGHT := 450.0    # minimap geometry sits at y = 400
const BORDER := 0.075           # the ring's width as a share of the radius (minimap_circle.gdshader)
const BLIP_OVER := 2.8          # a blip's diameter (with its outline) over the ring's width

@export var player_path: NodePath
@export var view_size := 180.0          # metres shown across the map at rest
@export var view_size_sprinting := 240.0

var player: Player
var blips: Array[Node3D] = []
var _blip_layer: Control

@onready var viewport: SubViewport = $SubViewport
@onready var cam: Camera3D = $SubViewport/Camera3D
@onready var map_rect: TextureRect = $Map
@onready var arrow: Polygon2D = $Arrow
@onready var north: Label = $North


func _ready() -> void:
	player = get_node_or_null(player_path)
	map_rect.texture = viewport.get_texture()
	cam.cull_mask = LAYER
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = view_size
	cam.near = 1.0
	cam.far = 100.0     # sees only the minimap layer band; keeps the world out of its frustum
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = MinimapGeometry.COLORS.sea
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	cam.environment = env
	# black outline behind the player arrow, like the radar arrow in San Andreas
	var outline := Polygon2D.new()
	outline.color = Color.BLACK
	var pts := PackedVector2Array()
	for v in arrow.polygon:
		pts.append(v * 1.35 + Vector2(0, -0.5))
	outline.polygon = pts
	outline.show_behind_parent = true
	arrow.add_child(outline)
	resized.connect(_layout)
	_layout()
	_blip_layer = Control.new()
	_blip_layer.name = "Blips"
	_blip_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_blip_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_blip_layer)
	move_child(_blip_layer, map_rect.get_index() + 1)
	_blip_layer.draw.connect(_draw_blips)
	_find_blips.call_deferred()


func _find_blips() -> void:
	blips.clear()
	for n in get_tree().get_nodes_in_group("map_blip"):
		blips.append(n as Node3D)


func _layout() -> void:
	arrow.position = size * 0.5


func _process(delta: float) -> void:
	if player == null:
		return
	# sized with the window and the HUD (GameHud.BIGGER), bottom-left
	var side := GameHud.radar_side(get_viewport_rect().size.y)
	if not is_equal_approx(size.x, side):
		offset_left = 24.0
		offset_right = 24.0 + side
		offset_top = -24.0 - side
		offset_bottom = -24.0
	var yaw := player.camera_rig.yaw()
	var p := player.get_global_transform_interpolated().origin
	cam.global_transform = Transform3D(
		Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, -PI / 2.0),
		Vector3(p.x, CAMERA_HEIGHT, p.z))
	var goal := view_size_sprinting if player.horizontal_speed() > player.jog_speed + 0.5 else view_size
	cam.size = lerpf(cam.size, goal, 1.0 - exp(-2.0 * delta))

	# screen angle (clockwise from up) of a world direction, given the map rotation
	var facing := -player.model.global_basis.z
	arrow.rotation = _screen_angle(facing, yaw)
	var n_angle := _screen_angle(Vector3.FORWARD, yaw)   # world north is -Z
	var radius := _ring_radius()
	north.position = size * 0.5 + Vector2(sin(n_angle), -cos(n_angle)) * radius - north.size * 0.5
	_blip_layer.queue_redraw()


func _draw_blips() -> void:
	if player == null:
		return
	var yaw := player.camera_rig.yaw()
	var fwd := Vector2(-sin(yaw), -cos(yaw))
	var right := Vector2(cos(yaw), -sin(yaw))
	var p := player.get_global_transform_interpolated().origin
	var px_per_m := size.x / cam.size
	var c := size * 0.5
	var ring := _ring_radius()
	var rim := ring - _ring_width() * 0.5      # inside this the blip is on the map itself
	var k := _blip_scale()
	for b in blips:
		var rel := Vector2(b.global_position.x - p.x, b.global_position.z - p.z)
		var s := Vector2(rel.dot(right), -rel.dot(fwd)) * px_per_m
		if s.length() > rim:
			s = s.normalized() * ring        # centred on the border ring
		draw_icon(_blip_layer, c + s, String(b.get_meta("blip", "")), k)
	# police after the player: small dots flashing blue and red, only inside the radar
	if Wanted.instance and player.stats.wanted > 0:
		var red := fmod(Time.get_ticks_msec() / 1000.0, 0.5) < 0.25
		for cop in Wanted.instance.cops:
			if not is_instance_valid(cop) or cop.is_down():
				continue
			var rel := Vector2(cop.global_position.x - p.x, cop.global_position.z - p.z)
			var s := Vector2(rel.dot(right), -rel.dot(fwd)) * px_per_m
			if s.length() > rim:
				continue
			_blip_layer.draw_circle(c + s, 5.0, Color.BLACK)
			_blip_layer.draw_circle(c + s, 3.6, Color(0.9, 0.12, 0.1) if red else Color(0.2, 0.4, 1.0))


## The border ring's width and the radius of its middle line, in pixels.
func _ring_width() -> float:
	return size.x * 0.5 * BORDER


func _ring_radius() -> float:
	return size.x * 0.5 - _ring_width() * 0.5


## draw_icon's scale so a blip is BLIP_OVER times the ring's width across (radius 9 + 1.5 outline at 1).
func _blip_scale() -> float:
	return _ring_width() * BLIP_OVER * 0.5 / 10.5


## Blip icon (police star, hospital cross, fire, anchor, ball), also used by the big map.
static func draw_icon(ci: CanvasItem, at: Vector2, kind: String, k: float) -> void:
	var r := 9.0 * k
	var fill: Color
	match kind:
		"police":
			fill = Color(0.16, 0.32, 0.85)
		"hospital":
			fill = Color(0.85, 0.1, 0.1)
		"fire_station":
			fill = Color(0.95, 0.45, 0.05)
		"port":
			fill = Color(0.05, 0.35, 0.65)
		"gym":
			fill = Color(0.92, 0.55, 0.10)
		"zoo":
			fill = Color(0.10, 0.55, 0.50)
		"museum":
			fill = Color(0.50, 0.25, 0.65)
		"range":
			fill = Color(0.80, 0.16, 0.12)
		_:
			fill = Color(0.2, 0.55, 0.25)
	ci.draw_circle(at, r + 1.5, Color(0, 0, 0, 0.8))
	ci.draw_circle(at, r, fill)
	var w := Color.WHITE
	match kind:
		"police":   # star
			var pts := PackedVector2Array()
			for i in 10:
				var rr := r * (0.68 if i % 2 == 0 else 0.3)
				var a := -PI / 2.0 + i * PI / 5.0
				pts.append(at + Vector2(cos(a), sin(a)) * rr)
			ci.draw_colored_polygon(pts, w)
		"hospital":  # cross
			ci.draw_rect(Rect2(at - Vector2(r * 0.6, r * 0.2), Vector2(r * 1.2, r * 0.4)), w)
			ci.draw_rect(Rect2(at - Vector2(r * 0.2, r * 0.6), Vector2(r * 0.4, r * 1.2)), w)
		"fire_station":  # flame
			ci.draw_colored_polygon(PackedVector2Array([
				at + Vector2(0, -r * 0.7), at + Vector2(r * 0.45, r * 0.05), at + Vector2(r * 0.35, r * 0.45),
				at + Vector2(0, r * 0.62), at + Vector2(-r * 0.35, r * 0.45), at + Vector2(-r * 0.45, r * 0.05)]), w)
		"port":  # anchor
			ci.draw_line(at + Vector2(0, -r * 0.55), at + Vector2(0, r * 0.55), w, 1.6 * k, true)
			ci.draw_line(at + Vector2(-r * 0.32, -r * 0.25), at + Vector2(r * 0.32, -r * 0.25), w, 1.6 * k, true)
			ci.draw_arc(at + Vector2(0, r * 0.05), r * 0.5, 0.15, PI - 0.15, 10, w, 1.6 * k, true)
			ci.draw_circle(at + Vector2(0, -r * 0.62), r * 0.14, w)
		"gym":  # dumbbell
			ci.draw_line(at - Vector2(r * 0.4, 0), at + Vector2(r * 0.4, 0), w, 1.8 * k, true)
			for s in [-1.0, 1.0]:
				ci.draw_rect(Rect2(at + Vector2(s * r * 0.42 - r * 0.12, -r * 0.4), Vector2(r * 0.24, r * 0.8)), w)
				ci.draw_rect(Rect2(at + Vector2(s * r * 0.66 - r * 0.07, -r * 0.24), Vector2(r * 0.14, r * 0.48)), w)
		"zoo":  # paw print
			ci.draw_circle(at + Vector2(0, r * 0.22), r * 0.3, w)
			for t in [[-0.42, -0.12], [-0.16, -0.42], [0.16, -0.42], [0.42, -0.12]]:
				ci.draw_circle(at + Vector2(t[0], t[1]) * r, r * 0.13, w)
		"museum":  # columns under a pediment
			ci.draw_colored_polygon(PackedVector2Array([at + Vector2(-r * 0.62, -r * 0.3), at + Vector2(0, -r * 0.66),
				at + Vector2(r * 0.62, -r * 0.3)]), w)
			for i in 3:
				ci.draw_rect(Rect2(at + Vector2(-r * 0.46 + i * r * 0.36, -r * 0.24), Vector2(r * 0.18, r * 0.62)), w)
			ci.draw_rect(Rect2(at + Vector2(-r * 0.6, r * 0.4), Vector2(r * 1.2, r * 0.16)), w)
		"range":  # target
			ci.draw_arc(at, r * 0.55, 0, TAU, 16, w, 1.4 * k, true)
			ci.draw_arc(at, r * 0.28, 0, TAU, 12, w, 1.4 * k, true)
			ci.draw_circle(at, r * 0.1, w)
		_:  # stadium: ball
			ci.draw_arc(at, r * 0.5, 0, TAU, 16, w, 1.6 * k, true)
			ci.draw_line(at - Vector2(r * 0.5, 0), at + Vector2(r * 0.5, 0), w, 1.2 * k, true)


static func _screen_angle(dir: Vector3, yaw: float) -> float:
	var fwd := Vector3(-sin(yaw), 0, -cos(yaw))
	var right := Vector3(cos(yaw), 0, -sin(yaw))
	return atan2(dir.dot(right), dir.dot(fwd))
