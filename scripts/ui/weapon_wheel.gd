class_name WeaponWheel
extends Control
## Hold the middle mouse button: a ring of every weapon slot opens in the middle of the screen
## and the game slows down (GTA V). Move the mouse towards a weapon (the camera stays still),
## let go to take it out. Weapons you don't carry are dimmed and can't be picked. The middle
## shows the highlighted weapon's name and ammo.

const SLOW := 0.25
const RADIUS := 250.0            # at 1080p
const INNER := 105.0
const PICK := 28.0               # mouse travel before a slot is picked

static var open := false
static var highlighted := ""      # the slot pointed at while open (the stats card shows it)

var player: Player
var selected := ""
var _aim := Vector2.ZERO
var _prev_scale := 1.0
var _icons := {}
var _font: Font
var _fade := 0.0


func setup(p: Player) -> void:
	player = p


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	for id in GameHud.WEAPON_ICONS:
		if ResourceLoader.exists(GameHud.WEAPON_ICONS[id]):
			_icons[id] = load(GameHud.WEAPON_ICONS[id])
	_font = HudFont.get_font()
	visible = false


func _input(event: InputEvent) -> void:
	if player == null or not player.use_device_input:
		return
	if event.is_action_pressed("weapon_wheel") and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		open_wheel()
		get_viewport().set_input_as_handled()
	elif event.is_action_released("weapon_wheel") and open:
		close_wheel(true)
		get_viewport().set_input_as_handled()
	elif open and event is InputEventMouseMotion:
		point((event as InputEventMouseMotion).relative)
		get_viewport().set_input_as_handled()


## Opens the wheel (on foot only), slowing the game down.
func open_wheel() -> bool:
	if open or player.state not in [Player.State.GROUND, Player.State.AIR] or DevMenu.open or BigMap.open:
		return false
	open = true
	selected = player.stats.weapon
	_aim = Vector2.ZERO
	_prev_scale = Engine.time_scale
	Engine.time_scale = _prev_scale * SLOW
	visible = true
	return true


## Closes it; with `take`, the highlighted weapon comes out.
func close_wheel(take: bool) -> void:
	if not open:
		return
	open = false
	Engine.time_scale = _prev_scale
	if take and selected != "" and player.stats.has_weapon(selected) and selected != player.stats.weapon:
		player.stats.set_weapon(selected)
		if player.gun:
			player.gun.reloading = 0.0
			player.gun.charge = -1.0


## Mouse movement (or a test) steers the pick: the slot in that direction.
func point(rel: Vector2) -> void:
	_aim = (_aim + rel).limit_length(160.0)
	if _aim.length() < PICK:
		return
	var ids := WeaponCatalog.ordered()
	var n := ids.size()
	# slot 0 (fists) at the top, then clockwise
	var a := fposmod(atan2(_aim.y, _aim.x) + PI * 0.5 + PI / n, TAU)
	var id: String = ids[int(a / TAU * n) % n]
	if player.stats.has_weapon(id):
		selected = id


func _process(delta: float) -> void:
	highlighted = selected if open else ""
	if open and player.state not in [Player.State.GROUND, Player.State.AIR]:
		close_wheel(false)
	var rd := delta / maxf(0.05, Engine.time_scale)
	_fade = move_toward(_fade, 1.0 if open else 0.0, rd * 8.0)
	visible = _fade > 0.0
	if visible:
		queue_redraw()


func _draw() -> void:
	var vs := get_viewport_rect().size
	var k := clampf(vs.y / 1080.0, 0.6, 2.0)
	var c := vs * 0.5
	var r_out := RADIUS * k
	var r_in := INNER * k
	var ids := WeaponCatalog.ordered()
	var n := ids.size()
	draw_rect(Rect2(Vector2.ZERO, vs), Color(0, 0, 0, 0.25 * _fade))
	for i in n:
		var id: String = ids[i]
		var mid := -PI * 0.5 + TAU * i / n
		var a0 := mid - PI / n + 0.025
		var a1 := mid + PI / n - 0.025
		var owned := player.stats.has_weapon(id)
		var sel := id == selected
		var col := Color(0.04, 0.04, 0.05, 0.78)
		if sel:
			col = Color(0.85, 0.85, 0.85, 0.85)
		elif owned:
			col = Color(0.12, 0.12, 0.14, 0.82)
		col.a *= _fade
		var pts := PackedVector2Array()
		for s in 13:
			var a := lerpf(a0, a1, s / 12.0)
			pts.append(c + Vector2(cos(a), sin(a)) * r_out)
		for s in 13:
			var a := lerpf(a1, a0, s / 12.0)
			pts.append(c + Vector2(cos(a), sin(a)) * r_in)
		draw_colored_polygon(pts, col)
		var ip := c + Vector2(cos(mid), sin(mid)) * (r_in + r_out) * 0.5
		var tex: Texture2D = _icons.get(id)
		var isz := 74.0 * k
		if tex:
			var tint := Color(1, 1, 1, _fade * (1.0 if owned else 0.22))
			if sel:
				tint = Color(0.08, 0.08, 0.08, _fade)
			draw_texture_rect(tex, Rect2(ip - Vector2.ONE * isz * 0.5, Vector2.ONE * isz), false, tint)
		if owned and WeaponCatalog.is_held(id) and _font:
			var st := player.stats
			var cnt := st.reserve(id) + st.clip(id)
			var txt := "%d" % cnt
			var fs := int(18 * k)
			var tw := _font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			draw_string_outline(_font, ip + Vector2(-tw * 0.5, isz * 0.62), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0, 0, 0, _fade))
			draw_string(_font, ip + Vector2(-tw * 0.5, isz * 0.62), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, _fade))
	# the middle: the highlighted weapon's name and ammo
	draw_circle(c, r_in - 6.0 * k, Color(0, 0, 0, 0.55 * _fade))
	if _font and selected != "":
		var name := WeaponCatalog.title(selected)
		var fs := int(26 * k)
		var tw := _font.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string_outline(_font, c + Vector2(-tw * 0.5, 0), name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 5, Color(0, 0, 0, _fade))
		draw_string(_font, c + Vector2(-tw * 0.5, 0), name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, _fade))
		var sub := ""
		if WeaponCatalog.is_gun(selected):
			sub = "%d / %d" % [player.stats.clip(selected), player.stats.reserve(selected)]
		elif WeaponCatalog.is_thrown(selected):
			sub = "x%d" % player.stats.reserve(selected)
		if sub != "":
			var fs2 := int(20 * k)
			var tw2 := _font.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, fs2).x
			draw_string_outline(_font, c + Vector2(-tw2 * 0.5, 30 * k), sub, HORIZONTAL_ALIGNMENT_LEFT, -1, fs2, 4, Color(0, 0, 0, _fade))
			draw_string(_font, c + Vector2(-tw2 * 0.5, 30 * k), sub, HORIZONTAL_ALIGNMENT_LEFT, -1, fs2, Color(0.55, 0.85, 0.45, _fade))
