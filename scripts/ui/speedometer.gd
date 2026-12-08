class_name Speedometer
extends Control
## Speedometer while in a vehicle, next to the minimap: a dial with a needle and ticks every
## 20 km/h, the speed in big HUD-font digits, km/h under it and a thin rev bar. Fades in when
## getting in and out when getting out.

const DESIGN_HEIGHT := 1080.0
const SIZE := Vector2(190.0, 170.0)
const A0 := deg_to_rad(150.0)          # dial from 150° ...
const SWEEP := deg_to_rad(240.0)       # ... sweeping 240° clockwise
const RED := Color(0.86, 0.16, 0.12)

var player: Player
var _alpha := 0.0
var _kmh := 0.0
var _max := 160.0
var _font: Font


func setup(p: Player) -> void:
	player = p


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	offset_left = 268.0
	offset_right = 268.0 + SIZE.x
	offset_top = -SIZE.y - 24.0
	offset_bottom = -24.0
	pivot_offset = Vector2(0, SIZE.y)
	_font = HudFont.get_font()
	modulate.a = 0.0


func _process(delta: float) -> void:
	if player == null:
		return
	var vh := get_viewport_rect().size.y
	scale = Vector2.ONE * GameHud.ui_scale(vh)
	offset_left = 24.0 + GameHud.radar_side(vh) + 14.0
	offset_right = offset_left + SIZE.x
	var v := player.vehicle as Vehicle if player.in_vehicle() else null
	var want := 1.0 if v != null and is_instance_valid(v) else 0.0
	_alpha = move_toward(_alpha, want, delta * 3.0)
	modulate.a = _alpha
	visible = _alpha > 0.0
	if v != null and is_instance_valid(v):
		_max = maxf(80.0, ceilf(float(v.spec.get("top", 40.0)) * 3.6 / 20.0) * 20.0 + 20.0)
		_kmh = lerpf(_kmh, absf(v.forward_speed()) * 3.6, 1.0 - exp(-10.0 * delta))
	if visible:
		queue_redraw()


func _draw() -> void:
	var c := Vector2(SIZE.x * 0.5, SIZE.y * 0.52)
	var r := 74.0
	draw_circle(c, r + 6.0, Color(0, 0, 0, 0.55))
	draw_arc(c, r + 5.0, 0, TAU, 64, Color(1, 1, 1, 0.18), 1.5, true)
	# red zone in the last 20 %
	draw_arc(c, r - 4.0, A0 + SWEEP * 0.8, A0 + SWEEP, 24, Color(RED, 0.85), 5.0, true)
	var step := 20.0
	var k := 0.0
	while k <= _max + 0.1:
		var a := A0 + SWEEP * k / _max
		var dir := Vector2(cos(a), sin(a))
		var major := int(k) % 40 == 0
		draw_line(c + dir * (r - (12.0 if major else 7.0)), c + dir * (r - 1.0), Color(1, 1, 1, 0.9 if major else 0.6), 2.5 if major else 1.5, true)
		if major:
			var s := str(int(k))
			var w := _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
			draw_string(_font, c + dir * (r - 24.0) + Vector2(-w * 0.5, 5.0), s, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 1, 1, 0.75))
		k += step
	# needle
	var na := A0 + SWEEP * clampf(_kmh / _max, 0.0, 1.0)
	var nd := Vector2(cos(na), sin(na))
	draw_line(c - nd * 10.0, c + nd * (r - 6.0), Color(0, 0, 0, 0.8), 6.0, true)
	draw_line(c - nd * 10.0, c + nd * (r - 6.0), RED, 3.0, true)
	draw_circle(c, 6.0, Color(0.12, 0.12, 0.12))
	draw_circle(c, 3.0, RED)
	# digits and unit
	var txt := "%d" % roundi(_kmh)
	var fs := 34
	var tw := _font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var tp := c + Vector2(-tw * 0.5, 50.0)
	draw_string_outline(_font, tp, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 7, Color.BLACK)
	draw_string(_font, tp, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1.0, 0.97, 0.88))
	var u := "km/h"
	var uw := _font.get_string_size(u, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	draw_string_outline(_font, c + Vector2(-uw * 0.5, 68.0), u, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, 4, Color.BLACK)
	draw_string(_font, c + Vector2(-uw * 0.5, 68.0), u, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1, 1, 1, 0.85))
	# rev bar
	var v := player.vehicle as Vehicle if player and player.in_vehicle() else null
	if v != null and is_instance_valid(v):
		# between the hub and the digits, clear of the "0" label and the digit tops
		var bar := Rect2(c.x - 30.0, c.y + 12.0, 60.0, 4.0)
		draw_rect(bar.grow(1.5), Color(0, 0, 0, 0.8))
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * clampf(v.rpm, 0.0, 1.0), bar.size.y)),
			RED if v.rpm > 0.85 else Color(0.96, 0.74, 0.22))
