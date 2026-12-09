class_name Crosshair
extends Control
## The free-aim crosshair (GTA SA, mouse aiming): four short arcs round a dot in the middle of
## the screen, opening up with the gun's spread (moving, firing), red over a living person.
## Only while aiming with RMB. Otherwise, on foot, a small white dot with a black rim marks
## the middle of the screen (where a shot from the hip goes).
## Hit markers over it when a bullet hits a living person: an X for a hit, an X with a dash
## either side for a headshot, red when it killed.

const MARK_TIME := 0.32
var player: Player
var _fade := 0.0
var _dot := 0.0
var _mark := ""
var _mark_t := 0.0
var _tick: AudioStreamPlayer


func setup(p: Player) -> void:
	player = p
	if p and p.gun:
		p.gun.marker.connect(show_marker)


func show_marker(kind: String) -> void:
	_mark = kind
	_mark_t = MARK_TIME
	# a soft tick with each marker, a brighter double note for a kill
	if _tick == null:
		_tick = AudioStreamPlayer.new()
		_tick.volume_db = -14.0
		add_child(_tick)
	_tick.stream = GunSound.get_stream("killmark" if kind.ends_with("kill") else "hitmark")
	_tick.play()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _process(delta: float) -> void:
	var on := player != null and player.gun != null and player.gun.aiming
	_fade = move_toward(_fade, 1.0 if on else 0.0, delta * 8.0)
	var dot := player != null and not on and not player.in_vehicle() \
		and player.state not in [Player.State.DEAD, Player.State.RAGDOLL]
	_dot = move_toward(_dot, 1.0 if dot else 0.0, delta * 8.0)
	_mark_t = maxf(0.0, _mark_t - delta)
	visible = _fade > 0.0 or _dot > 0.0 or _mark_t > 0.0
	if visible:
		queue_redraw()


func _draw() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var vs := get_viewport_rect().size
	var c := vs * 0.5
	if _mark_t > 0.0:
		_draw_marker(c)
	if _dot > 0.0 and _fade <= 0.0:
		draw_circle(c, 3.4, Color(0, 0, 0, 0.85 * _dot))
		draw_circle(c, 2.2, Color(1, 1, 1, _dot))
	if _fade <= 0.0:
		return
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


## Four diagonal strokes round the middle (an X with a gap in the centre); a headshot adds a
## short horizontal dash on either side. White, or red for a kill. It pops out a little and fades.
func _draw_marker(c: Vector2) -> void:
	var k := _mark_t / MARK_TIME                       # 1 -> 0
	var grow := 1.0 + 0.25 * (1.0 - k)
	var kill := _mark.ends_with("kill")
	var col := Color(0.95, 0.1, 0.08) if kill else Color(1, 1, 1)
	col.a = clampf(k * 1.6, 0.0, 1.0)
	var shadow := Color(0, 0, 0, 0.65 * col.a)
	var r0 := 7.0 * grow
	var r1 := 16.0 * grow
	var segs := []
	for i in 4:
		var d := Vector2.from_angle(PI * 0.25 + i * PI * 0.5)
		segs.append([c + d * r0, c + d * r1])
	if _mark.begins_with("head"):
		for sx in [-1.0, 1.0]:
			segs.append([c + Vector2(sx * (r1 + 5.0), 0), c + Vector2(sx * (r1 + 15.0 * grow), 0)])
	for sg in segs:
		draw_line(sg[0], sg[1], shadow, 5.0, true)
	for sg in segs:
		draw_line(sg[0], sg[1], col, 2.6, true)
