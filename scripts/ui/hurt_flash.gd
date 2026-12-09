class_name HurtFlash
extends Control
## Taking damage: the edges of the screen flash red for a moment, stronger for a bigger hit
## (and a slow red pulse while health is low). Drawn as soft bands along the four edges.

var player: Player
var flash := 0.0          # 0..1, the hit just taken
var _low := 0.0


func setup(p: Player) -> void:
	player = p
	p.stats.health_changed.connect(_on_health)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _on_health(_value: float, delta: float) -> void:
	if delta < -0.5 and not player.stats.is_dead():
		flash = clampf(maxf(flash, 0.35 + -delta / 60.0), 0.0, 1.0)


func _process(delta: float) -> void:
	var rd := delta / maxf(0.05, Engine.time_scale)
	flash = move_toward(flash, 0.0, rd * 1.8)
	var low := player != null and not player.stats.is_dead() and player.stats.health < 25.0
	_low = move_toward(_low, 1.0 if low else 0.0, rd * 2.0)
	queue_redraw()


func _draw() -> void:
	var pulse := _low * (0.18 + 0.12 * sin(Time.get_ticks_msec() * 0.006))
	var a := maxf(flash * 0.55, pulse)
	if a <= 0.01:
		return
	var vs := get_viewport_rect().size
	var band := vs.y * 0.22
	var red := Color(0.75, 0.0, 0.0, a)
	var clear := Color(0.75, 0.0, 0.0, 0.0)
	# four soft bands, opaque at the edge, fading inwards
	_band(Vector2.ZERO, Vector2(vs.x, 0), Vector2(vs.x, band), Vector2(0, band), red, clear)
	_band(Vector2(0, vs.y), Vector2(vs.x, vs.y), Vector2(vs.x, vs.y - band), Vector2(0, vs.y - band), red, clear)
	_band(Vector2.ZERO, Vector2(0, vs.y), Vector2(band, vs.y), Vector2(band, 0), red, clear)
	_band(Vector2(vs.x, 0), Vector2(vs.x, vs.y), Vector2(vs.x - band, vs.y), Vector2(vs.x - band, 0), red, clear)


func _band(a: Vector2, b: Vector2, c: Vector2, d: Vector2, edge: Color, inner: Color) -> void:
	draw_polygon(PackedVector2Array([a, b, c, d]), PackedColorArray([edge, edge, inner, inner]))
