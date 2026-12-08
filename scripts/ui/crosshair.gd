class_name Crosshair
extends Control
## The free-aim crosshair (GTA SA, mouse aiming): four short arcs round a dot in the middle of
## the screen, opening up with the gun's spread (moving, firing), red over a living person.
## Only while aiming with RMB.

var player: Player
var _fade := 0.0


func setup(p: Player) -> void:
	player = p


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _process(delta: float) -> void:
	var on := player != null and player.gun != null and player.gun.aiming
	_fade = move_toward(_fade, 1.0 if on else 0.0, delta * 8.0)
	visible = _fade > 0.0
	if visible:
		queue_redraw()


func _draw() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var vs := get_viewport_rect().size
	var c := vs * 0.5
	var half_h := vs.y * 0.5
	var spread := deg_to_rad(player.gun.spread_now)
	var r := clampf(tan(spread) / tan(deg_to_rad(cam.fov) * 0.5) * half_h, 7.0, vs.y * 0.2) + 5.0
	var col := Color(0.95, 0.12, 0.1) if player.gun.target_alive else Color(1, 1, 1)
	col.a = 0.9 * _fade
	var shadow := Color(0, 0, 0, 0.6 * _fade)
	for i in 4:
		var a := PI * 0.25 + i * PI * 0.5
		draw_arc(c, r, a - 0.42, a + 0.42, 10, shadow, 4.0, true)
		draw_arc(c, r, a - 0.42, a + 0.42, 10, col, 2.0, true)
	draw_circle(c, 2.6, shadow)
	draw_circle(c, 1.6, col)
