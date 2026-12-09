class_name WeaponStats
extends Control
## A weapon's numbers in the bottom-right corner while the weapon wheel is open, for the slot
## pointed at (GTA V's weapon wheel card): the name, then one stat per line, with a bar where comparing guns helps (scaled
## against the best gun in the catalog):
##   guns:      damage, fire rate (rounds/min, semi or auto), accuracy, range, magazine,
##              max carried, reload time
##   thrown:    damage, blast radius / fire time, fuse, max carried
## Hidden with fists and when the wheel is closed. While it shows, the area name (LocationHud) move up above it.

const DESIGN_HEIGHT := 1080.0
const W := 300.0
const ROW := 21.0
const BAR_W := 110.0
const PAD := 12.0
const ACCENT := Color(0.96, 0.74, 0.22)

var player: Player
var location_hud: Control
var _alpha := 0.0
var _rows: Array = []          # [label, value text, bar 0..1 or -1]
var _title := ""
var _for := ""
var _font: Font
var _loc_base := Vector2.ZERO  # LocationHud offsets (top, bottom) as laid out in the scene


func setup(p: Player, loc: Control) -> void:
	player = p
	location_hud = loc
	if loc:
		_loc_base = Vector2(loc.offset_top, loc.offset_bottom)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	offset_left = -W - 28.0
	offset_right = -28.0
	offset_top = -200.0
	offset_bottom = -24.0
	pivot_offset = Vector2(W, 176.0)
	_font = HudFont.get_font()
	modulate.a = 0.0


## The lines for weapon id (also used by the tests).
static func rows_for(id: String) -> Array:
	var s := WeaponCatalog.get_spec(id)
	var rows := []
	if WeaponCatalog.is_gun(id):
		var best := _best()
		var rpm := 60.0 / float(s.rate)
		var total := float(s.damage) * int(s.get("pellets", 1))
		rows.append(["Damage", "%d" % roundi(total) + (" (%d pellets)" % int(s.pellets) if int(s.get("pellets", 1)) > 1 else ""), minf(1.0, total / best.damage)])
		rows.append(["Fire rate", "%d rpm %s" % [roundi(rpm), "auto" if s.auto else "semi"], rpm / best.rpm])
		# accuracy from the aimed cone: 0° = 100 %, 2.5° = 0 %
		var acc := clampf(1.0 - float(s.spread) / 2.5, 0.05, 1.0)
		rows.append(["Accuracy", "%d %%" % roundi(acc * 100.0), acc])
		if s.has("far"):
			# falloff guns: the distance they still hurt at
			rows.append(["Range", "close: %d m" % roundi(float(s.far)), float(s.far) / best.range])
		else:
			rows.append(["Range", "%d m" % roundi(float(s.range)), float(s.range) / best.range])
		rows.append(["Magazine", "%d" % int(s.clip), -1.0])
		rows.append(["Max carried", "%d + %d" % [int(s.clip), int(s.get("max", 0))], -1.0])
		rows.append(["Reload", "%.1f s" % float(s.reload), -1.0])
	elif WeaponCatalog.is_thrown(id):
		if id == "molotov":
			rows.append(["Fire", "%d /s for %d s" % [roundi(float(s.damage) * 4.0), roundi(float(s.burn))], -1.0])
			rows.append(["Fire radius", "%.1f m" % float(s.radius), -1.0])
		else:
			rows.append(["Damage", "%d" % roundi(float(s.damage)), -1.0])
		if s.has("fuse"):
			rows.append(["Blast radius", "%.0f m" % float(s.radius), -1.0])
			rows.append(["Fuse", "%.0f s" % float(s.fuse), -1.0])
		rows.append(["Throw", "%d-%d m/s" % [roundi(float(s.throw[0])), roundi(float(s.throw[1]))], -1.0])
		rows.append(["Max carried", "%d" % int(s.get("max", 0)), -1.0])
	return rows


static func _best() -> Dictionary:
	var b := {"damage": 1.0, "rpm": 1.0, "range": 1.0}
	for id: String in WeaponCatalog.WEAPONS:
		if WeaponCatalog.is_gun(id):
			var s := WeaponCatalog.get_spec(id)
			b.damage = maxf(b.damage, float(s.damage))
			b.rpm = maxf(b.rpm, 60.0 / float(s.rate))
			b.range = maxf(b.range, float(s.range))
	return b


func _process(delta: float) -> void:
	if player == null:
		return
	scale = Vector2.ONE * clampf(get_viewport_rect().size.y / DESIGN_HEIGHT, 0.6, 2.0)
	# only while choosing on the weapon wheel, for the slot pointed at
	var id := WeaponWheel.highlighted if WeaponWheel.open else _for
	var want := 1.0 if WeaponWheel.open and WeaponCatalog.is_held(id) else 0.0
	_alpha = move_toward(_alpha, want, delta * 4.0)
	modulate.a = _alpha
	visible = _alpha > 0.0
	if id != _for:
		_for = id
		_title = WeaponCatalog.title(id)
		_rows = rows_for(id)
	# the location names sit above the card while it shows
	if location_hud:
		var h := (_height() + 10.0) * scale.y * smoothstep(0.0, 1.0, _alpha)
		location_hud.offset_top = _loc_base.x - h
		location_hud.offset_bottom = _loc_base.y - h
	if visible:
		queue_redraw()


func _height() -> float:
	return PAD * 2.0 + 26.0 + _rows.size() * ROW


func _draw() -> void:
	if _rows.is_empty():
		return
	var h := _height()
	var top := size.y - h
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0, 0, 0, 0.55)
	box.set_corner_radius_all(10)
	box.set_border_width_all(1)
	box.border_color = Color(1, 1, 1, 0.15)
	draw_style_box(box, Rect2(0, top, W, h))
	var x := PAD
	var y := top + PAD + 20.0
	draw_string_outline(_font, Vector2(x, y), _title, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, 4, Color.BLACK)
	draw_string(_font, Vector2(x, y), _title, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, ACCENT)
	y += 8.0
	for r: Array in _rows:
		y += ROW
		draw_string(_font, Vector2(x, y), r[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1, 1, 1, 0.75))
		var vx := W - PAD
		var frac: float = r[2]
		if frac >= 0.0:
			var bar := Rect2(W - PAD - BAR_W, y - 9.0, BAR_W, 6.0)
			draw_rect(bar.grow(1.0), Color(0, 0, 0, 0.8))
			draw_rect(Rect2(bar.position, Vector2(BAR_W * clampf(frac, 0.0, 1.0), bar.size.y)), Color(1, 1, 1, 0.85))
			vx = bar.position.x - 8.0
		var vw := _font.get_string_size(r[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		draw_string(_font, Vector2(vx - vw, y), r[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1, 1, 1, 0.95))
