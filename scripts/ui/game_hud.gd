class_name GameHud
extends Control
## GTA San Andreas-style HUD in the top-right corner, SA-sized (laid out for 1080p and scaled
## with the window height):
##   weapon icon (left); under it the name (fists) or the ammo, clip / reserve
##   health (red) and armour (white-grey) bars, and the breath bar above them: O2 (light blue,
##   bubbles) in the water, the lungs (pink, sprinting stamina) on land while in use
##   money in green Pricedown, Cape Verdean escudos written the local way: 00017438$00
##   (the cifrão is the decimal separator; cents are always 00), on odometer reels that roll to
##   the new value, the leading zeros dimmed (MoneyCounter)
##   wanted stars: only while wanted (the empty ones as dim outlines); gold, flashing white for
##     3 s after a change and blinking white while the police search
## Bars flash white when hit; health blinks under 25 %.

const DESIGN_HEIGHT := 1080.0
const BIGGER := 1.3                 # everything on the HUD, over SA's own size (user request)
const RADAR := 230.0                # the radar's side at 1080p, before BIGGER
const WIDTH := 330.0
const ICON := 104.0
const ICON_RADIUS := 18.0
const BAR_W := 172.0
const BAR_X := WIDTH - BAR_W
const BAR_H := 6.0
const ARMOR_Y := 6.0
const HEALTH_Y := 20.0
const STAR_SIZE := 21.0
const HEALTH := Color(0.71, 0.10, 0.11)
const ARMOR := Color(0.88, 0.88, 0.88)
const AIR := Color(0.67, 0.80, 0.95)
const LUNGS := Color(0.93, 0.66, 0.70)     # the same bar out of the water: the lungs (breath for sprinting)
const MONEY := Color(0.30, 0.62, 0.24)
const STAR := Color(0.96, 0.74, 0.22)

var player: Player
var _money: MoneyCounter
var _weapon_label: Label
var _icons := {}
var _flash := {"health": 0.0, "armor": 0.0}
var _star_flash := 0.0
var _t := 0.0
var _dry := 0.0          # seconds out of the water (the bar turns from O2 to lungs after 1 s)
var _lungs := 0.0        # 0 = O2 look, 1 = lungs look (cross-faded)
var _breath_alpha := 0.0
var _breath_shown := 0.0 # what the bar shows (eased, so a jump between values glides)


func setup(p: Player) -> void:
	player = p


## The HUD's scale for a window this tall (1080p is 1, times BIGGER).
static func ui_scale(height: float) -> float:
	return clampf(height / DESIGN_HEIGHT, 0.6, 2.0) * BIGGER


## The radar's side in pixels (the speedometer sits beside it).
static func radar_side(height: float) -> float:
	return roundf(RADAR * ui_scale(height))


## 17438 -> "00017438$00"
static func escudos(amount: int) -> String:
	return "%08d$00" % amount


## Under the weapon icon: "Fists", or the ammo as clip / reserve: 17 / 43 (rounds in the
## magazine, then the spare rounds). (also used by the weapon wheel)
static func ammo_text(st: PlayerStats) -> String:
	if WeaponCatalog.is_thrown(st.weapon):
		return "%d" % st.reserve()
	if not WeaponCatalog.is_gun(st.weapon):
		return WeaponCatalog.title(st.weapon)
	if st.infinite_ammo:
		return "%d / inf" % st.clip()
	return "%d / %d" % [st.clip(), st.reserve()]


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_TOP_RIGHT)
	offset_left = -WIDTH - 18.0
	offset_right = -18.0
	offset_top = 14.0
	offset_bottom = 14.0 + 150.0
	pivot_offset = Vector2(WIDTH, 0)
	_money = MoneyCounter.new()
	_money.color = MONEY
	_money.position = Vector2(ICON + 6.0, 30.0)
	_money.size = Vector2(WIDTH - ICON - 6.0, 38)
	add_child(_money)
	_weapon_label = HudFont.label(13, Color(0.95, 0.95, 0.95), 3)
	_weapon_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_weapon_label.position = Vector2(0, ICON + 2.0)
	_weapon_label.size = Vector2(ICON, 16)
	add_child(_weapon_label)
	for id in WeaponCatalog.WEAPONS:
		var path := WeaponCatalog.icon_path(id)
		if path != "":
			_icons[id] = load(path)
	if player:
		_money.set_now(player.stats.money)
		player.stats.health_changed.connect(func(_v: float, d: float) -> void:
			if d < 0.0: _flash.health = 0.35)
		player.stats.armor_changed.connect(func(_v: float) -> void: _flash.armor = 0.35)
		player.stats.wanted_changed.connect(func(_l: int) -> void: _star_flash = 3.0)


func _process(delta: float) -> void:
	if player == null:
		return
	_t += delta
	scale = Vector2.ONE * ui_scale(get_viewport_rect().size.y)
	_money.target = player.stats.money
	_weapon_label.text = ammo_text(player.stats)
	for k in _flash:
		_flash[k] = maxf(0.0, _flash[k] - delta)
	_star_flash = maxf(0.0, _star_flash - delta)
	# the breath bar: one value (the player's breath) shown two ways. In the water it is the O2;
	# a second out of it, it fades over to the lungs (stamina for sprinting). Hopping in and
	# out at the shore only shifts the colour a little: the value itself never jumps.
	var wet := player.breath_in_water()
	_dry = 0.0 if wet else _dry + delta
	_lungs = move_toward(_lungs, 1.0 if _dry > 1.0 else 0.0, delta * 2.0)
	var full := player.oxygen >= player.max_oxygen - 0.05
	var want := 1.0 if (wet or not full or player.exertion() > 0.0) else 0.0
	# full again on land: stays a moment, then fades out
	_breath_alpha = move_toward(_breath_alpha, want, delta * (6.0 if want > 0.0 else 0.8))
	_breath_shown = lerpf(_breath_shown, player.oxygen / player.max_oxygen, 1.0 - exp(-delta * 12.0))
	queue_redraw()


## San Andreas order, right-aligned beside the weapon slot: armour (only drawn while you have
## some, its place kept), health under it, the money, the wanted stars. O2 sits above the armour.
func _draw() -> void:
	if player == null:
		return
	var s := player.stats
	_draw_weapon_icon(Rect2(0, 0, ICON, ICON))
	if _breath_alpha > 0.01:
		_draw_breath(Rect2(BAR_X + BAR_W * 0.45, ARMOR_Y - 12.0, BAR_W * 0.55, BAR_H))
	if s.armor > 0.0 or _flash.armor > 0.0:
		_bar(Rect2(BAR_X, ARMOR_Y, BAR_W, BAR_H), s.armor / s.MAX_ARMOR, ARMOR, _flash.armor)
	var blink := s.health < s.MAX_HEALTH * 0.25 and fmod(_t, 0.6) < 0.3
	_bar(Rect2(BAR_X, HEALTH_Y, BAR_W, BAR_H), 0.0 if blink else s.health / s.MAX_HEALTH, HEALTH, _flash.health)
	_draw_stars(72.0)


## The breath bar with its icon on the left: bubbles (O2) or a pair of lungs, cross-faded.
## Winded (out of breath on land), it blinks.
func _draw_breath(r: Rect2) -> void:
	var a := _breath_alpha
	var col := AIR.lerp(LUNGS, _lungs)
	var blink := player.winded and fmod(_t, 0.5) < 0.25
	modulate_draw(a)
	_bar(r, _breath_shown, col, 0.35 if blink else 0.0)
	var c := Vector2(r.position.x - 10.0, r.position.y + r.size.y * 0.5)
	var ink := Color(0, 0, 0, 0.95 * a)
	# bubbles
	if _lungs < 0.99:
		var b := Color(AIR, a * (1.0 - _lungs))
		for o: Vector3 in [Vector3(-2.5, 1.5, 3.2), Vector3(2.8, -2.2, 2.2)]:
			draw_circle(c + Vector2(o.x, o.y), o.z + 1.2, Color(ink, ink.a * (1.0 - _lungs)))
			draw_circle(c + Vector2(o.x, o.y), o.z, b)
	# lungs: two lobes either side of the windpipe
	if _lungs > 0.01:
		var l := Color(LUNGS, a * _lungs)
		for sx: float in [-1.0, 1.0]:
			var lobe := PackedVector2Array()
			for i in 12:
				var t := TAU * i / 12.0
				lobe.append(c + Vector2(sx * 3.2 + cos(t) * 2.8, 1.2 + sin(t) * 4.4))
			draw_colored_polygon(lobe, Color(ink, ink.a * _lungs))
			var inner := PackedVector2Array()
			for p in lobe:
				inner.append(c + (p - c - Vector2(sx * 3.2, 1.2)) * 0.72 + Vector2(sx * 3.2, 1.2))
			draw_colored_polygon(inner, l)
		draw_line(c + Vector2(0, -5.5), c + Vector2(0, -1.0), Color(ink, ink.a * _lungs), 2.6)
		draw_line(c + Vector2(0, -5.5), c + Vector2(0, -1.0), l, 1.2)
	modulate_draw(1.0)


var _draw_alpha := 1.0


## Alpha for the bar drawn next (fading the breath bar in and out).
func modulate_draw(a: float) -> void:
	_draw_alpha = a


func _bar(r: Rect2, frac: float, col: Color, flash: float) -> void:
	if _draw_alpha < 0.999:
		col.a *= _draw_alpha
		draw_rect(r.grow(2.0), Color(0, 0, 0, 0.95 * _draw_alpha))
		draw_rect(r, Color(col.darkened(0.72), _draw_alpha))
		var wa := r.size.x * clampf(frac, 0.0, 1.0)
		if wa > 0.0:
			draw_rect(Rect2(r.position, Vector2(wa, r.size.y)), col)
		if flash > 0.0:
			draw_rect(r, Color(1, 1, 1, flash * 1.6 * _draw_alpha))
		return
	draw_rect(r.grow(2.0), Color(0, 0, 0, 0.95))
	draw_rect(r, col.darkened(0.72))
	var w := r.size.x * clampf(frac, 0.0, 1.0)
	if w > 0.0:
		draw_rect(Rect2(r.position, Vector2(w, r.size.y)), col)
		draw_rect(Rect2(r.position, Vector2(w, 1.5)), col.lightened(0.3))
	if flash > 0.0:
		draw_rect(r, Color(1, 1, 1, flash * 1.6))


## The outline of a rounded rectangle (corner radius rad, seg points per corner), clockwise.
static func rounded_rect(r: Rect2, rad: float, seg: int) -> PackedVector2Array:
	rad = minf(rad, minf(r.size.x, r.size.y) * 0.5)
	var pts := PackedVector2Array()
	var corners := [[r.position + Vector2(r.size.x - rad, rad), -PI * 0.5],
		[r.position + r.size - Vector2(rad, rad), 0.0],
		[r.position + Vector2(rad, r.size.y - rad), PI * 0.5],
		[r.position + Vector2(rad, rad), PI]]
	for cn in corners:
		for i in seg + 1:
			var a: float = float(cn[1]) + PI * 0.5 * i / seg
			pts.append((cn[0] as Vector2) + Vector2(cos(a), sin(a)) * rad)
	return pts


func _draw_stars(y: float) -> void:
	if player.stats.wanted <= 0:
		return
	var gap := 3.0
	var x0 := WIDTH - (STAR_SIZE + gap) * 5.0
	var flashing := _star_flash > 0.0 and fmod(_star_flash, 0.4) < 0.2
	# out of the police's sight: the stars blink slowly while they search (GTA SA)
	if not flashing and player.stats.wanted > 0 and Wanted.instance and Wanted.instance.searching:
		flashing = fmod(Time.get_ticks_msec() / 1000.0, 0.9) < 0.35
	for i in 5:
		var c := Vector2(x0 + i * (STAR_SIZE + gap) + STAR_SIZE * 0.5, y + STAR_SIZE * 0.5)
		var lit := i >= 5 - player.stats.wanted     # GTA fills stars from the right
		var pts := _star_points(c, STAR_SIZE * 0.5, STAR_SIZE * 0.22)
		var outline := pts.duplicate()
		outline.append(pts[0])
		if lit:
			draw_colored_polygon(_star_points(c, STAR_SIZE * 0.5 + 2.0, STAR_SIZE * 0.22 + 2.0), Color.BLACK)
			draw_colored_polygon(pts, Color(1, 1, 1) if flashing else STAR)
		else:
			draw_colored_polygon(pts, Color(0, 0, 0, 0.35))
			draw_polyline(outline, Color(0, 0, 0, 0.9), 2.5, true)
			draw_polyline(outline, Color(STAR, 0.45), 1.2, true)


func _star_points(c: Vector2, outer: float, inner: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 10:
		var a := -PI * 0.5 + i * PI / 5.0
		pts.append(c + Vector2(cos(a), sin(a)) * (outer if i % 2 == 0 else inner))
	return pts


## The weapon slot: a rounded square in the weapon's colour (as on the wheel), lit from above:
## a gradient from a lighter top to a darker bottom, with a black rim and the white icon on it.
func _draw_weapon_icon(r: Rect2) -> void:
	var col := WeaponCatalog.color_of(player.stats.weapon)
	var top := col.lightened(0.32)
	var bottom := col.darkened(0.38)
	top.a = 0.94
	bottom.a = 0.94
	var pts := rounded_rect(r, ICON_RADIUS, 6)
	var cols := PackedColorArray()
	for q in pts:
		cols.append(top.lerp(bottom, clampf((q.y - r.position.y) / r.size.y, 0.0, 1.0)))
	draw_polygon(pts, cols)
	var rim := pts.duplicate()
	rim.append(pts[0])
	draw_polyline(rim, Color(0, 0, 0, 0.9), 3.0, true)
	var tex: Texture2D = _icons.get(player.stats.weapon)
	if tex:
		draw_texture_rect(tex, r.grow(-r.size.x * 0.03), false)     # big: nearly the whole tile
