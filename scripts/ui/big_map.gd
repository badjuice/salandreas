class_name BigMap
extends CanvasLayer
## Full-screen map on M, like the pause map in GTA San Andreas. It uses the same flat
## minimap geometry (render layer 20), seen from straight above with north up. The game
## pauses while it is open.
##   M or Esc close · mouse wheel or +/- zoom · drag or WASD/arrows pan · C centres on the player
##   1–6 (or the legend's boxes) show / hide each layer
## Layers: landmark blips (police, hospital, fire station, port, stadium…), parked vehicles,
## weapon pickups, health and armour pickups, place names, neighbourhood borders.
##
## Drawing is split so a drag costs almost nothing: the borders are drawn once per zoom
## level in world units (a Node2D whose transform follows the pan), the names, blips and the
## player arrow once per zoom level in pixels round a reference centre (a Node2D moved by
## the pan), and the 3D map texture is re-rendered only when the view changes (the game is
## paused, nothing on the map moves).

const LAYER := 1 << 19
const ZOOM_MIN := 80.0          # metres shown top to bottom
const PAN_SPEED := 0.8          # screen heights per second with the keys
const CFG_PATH := "user://map.cfg"
## The toggleable layers, in legend (and number key) order: id, legend text, legend icon.
const LAYERS := [
	["landmarks", "Landmarks", "hospital"],
	["vehicles", "Parked vehicles", "car"],
	["weapons", "Weapons", "weapon"],
	["pickups", "Health & armour", "health"],
	["names", "Place names", ""],
	["borders", "Borders", ""],
]

static var open := false        # read by the camera rig: clicks don't recapture the mouse
static var shown := {"landmarks": true, "vehicles": true, "weapons": true, "pickups": true, "names": true, "borders": true}

var main: Node3D
var player: Player
var _root: Control
var _viewport: SubViewport
var _cam: Camera3D
var _borders_layer: Node2D      # world units: transform = pan and zoom
var _marks_layer: Node2D        # pixels round _ref: moved by the pan
var _overlay: Control           # screen-fixed: scale bar, north
var _legend: PanelContainer
var _checks := {}
var _map: MapData
var _borders := PackedVector2Array()   # neighbourhood borders, world XZ segment pairs
var _load_task := -1
# frames left to render the map's viewport: a one-off render can show the camera as it was a
# step or two earlier (the zoom after a burst of wheel steps), so a change renders a few frames
var _render_frames := 0
var _center := Vector2.ZERO     # world x, z at the middle of the screen
var _size := 500.0
var _zoom_max := 1800.0
var _ref := Vector2.ZERO        # _center when the marks were last drawn
var _ref_mpp := 0.0             # metres per pixel then
var _dragging := false
var _was_captured := false


func setup(p_main: Node3D) -> void:
	main = p_main
	player = main.get_node("Player")


func _ready() -> void:
	layer = 60
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_settings()
	# the map data and the border lines (a walk over every cell) load in the background, so
	# the first M press doesn't stall
	_load_task = WorkerThreadPool.add_task(_load_map, false, "big map data")
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.visible = false
	add_child(_root)
	_viewport = SubViewport.new()
	_viewport.own_world_3d = false
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_viewport.msaa_3d = Viewport.MSAA_4X
	_root.add_child(_viewport)
	_cam = Camera3D.new()
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_cam.cull_mask = LAYER
	_cam.near = 1.0
	_cam.far = 100.0
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = MinimapGeometry.COLORS.sea
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	_cam.environment = env
	_viewport.add_child(_cam)
	var tex := TextureRect.new()
	tex.set_anchors_preset(Control.PRESET_FULL_RECT)
	tex.texture = _viewport.get_texture()
	tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(tex)
	_borders_layer = Node2D.new()
	_borders_layer.draw.connect(_draw_borders)
	_root.add_child(_borders_layer)
	_marks_layer = Node2D.new()
	_marks_layer.draw.connect(_draw_marks)
	_root.add_child(_marks_layer)
	_overlay = Control.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.draw.connect(_draw_overlay)
	_root.add_child(_overlay)
	_build_legend()
	var hint := Label.new()
	hint.text = "M close  ·  wheel zoom  ·  drag / WASD pan  ·  C centre on player  ·  1–6 layers"
	hint.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hint.offset_top = -40
	hint.offset_left = -360
	hint.offset_right = 360
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_color_override("font_outline_color", Color.BLACK)
	hint.add_theme_constant_override("outline_size", 5)
	_root.add_child(hint)
	_root.gui_input.connect(_on_gui_input)


func _exit_tree() -> void:
	if _load_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_load_task)
		_load_task = -1


func _load_map() -> void:
	var m := MapData.shared()
	var b := _district_borders(m)
	_borders = b
	_map = m


func _wait_map() -> void:
	if _load_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_load_task)
		_load_task = -1
		# the whole map fits (top to bottom, or side to side on a tall window) with a margin
		var vs := get_viewport().get_visible_rect().size
		var wr := _map.world_rect()
		_zoom_max = maxf(wr.size.y, wr.size.x * vs.y / maxf(1.0, vs.x)) * 1.08


# ------------------------------------------------------------------- legend --

func _build_legend() -> void:
	_legend = PanelContainer.new()
	_legend.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_legend.position = Vector2(24, 24)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0.6)
	sb.set_corner_radius_all(4)
	sb.set_content_margin_all(10)
	_legend.add_theme_stylebox_override("panel", sb)
	_root.add_child(_legend)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	_legend.add_child(box)
	var title := Label.new()
	title.text = "Legend"
	title.add_theme_font_override("font", HudFont.get_font())
	title.add_theme_font_size_override("font_size", 22)
	box.add_child(title)
	for i in LAYERS.size():
		var id: String = LAYERS[i][0]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		box.add_child(row)
		var cb := CheckBox.new()
		cb.button_pressed = shown[id]
		cb.focus_mode = Control.FOCUS_NONE
		cb.text = "%d  %s" % [i + 1, LAYERS[i][1]]
		cb.toggled.connect(func(on: bool) -> void: _set_shown(id, on))
		row.add_child(cb)
		_checks[id] = cb
		var icon := Control.new()
		icon.custom_minimum_size = Vector2(22, 22)
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var kind: String = LAYERS[i][2]
		icon.draw.connect(func() -> void: _legend_icon(icon, id, kind))
		row.add_child(icon)
		row.move_child(icon, 0)


func _legend_icon(ci: Control, id: String, kind: String) -> void:
	var c := ci.size * 0.5
	if kind != "":
		draw_blip(ci, c, kind, 0.95)
	elif id == "names":
		var f := HudFont.get_font()
		ci.draw_string_outline(f, c + Vector2(-8, 7), "Ab", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, 4, Color.BLACK)
		ci.draw_string(f, c + Vector2(-8, 7), "Ab", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(1.0, 0.97, 0.88))
	else:
		for x in [-9.0, -1.0, 7.0]:
			ci.draw_line(c + Vector2(x, 0), c + Vector2(x + 4, 0), Color.BLACK, 4.0)
			ci.draw_line(c + Vector2(x, 0), c + Vector2(x + 4, 0), Color(1, 0.95, 0.8), 2.0)


func _set_shown(id: String, on: bool) -> void:
	if shown[id] == on:
		return
	shown[id] = on
	if _checks.has(id) and (_checks[id] as CheckBox).button_pressed != on:
		(_checks[id] as CheckBox).set_pressed_no_signal(on)
	_save_settings()
	_borders_layer.queue_redraw()
	_marks_layer.queue_redraw()


func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(CFG_PATH) != OK:
		return
	for id in shown:
		shown[id] = bool(cfg.get_value("layers", id, true))


func _save_settings() -> void:
	var cfg := ConfigFile.new()
	for id in shown:
		cfg.set_value("layers", id, shown[id])
	cfg.save(CFG_PATH)


# ------------------------------------------------------------- open / close --

func toggle() -> void:
	if open:
		close()
	else:
		show_map()


func show_map() -> void:
	if DevMenu.open:
		return
	_wait_map()
	open = true
	_root.visible = true
	_viewport.size = get_viewport().get_visible_rect().size
	var p := player.global_position
	_center = Vector2(p.x, p.z)
	_size = 500.0
	_ref_mpp = 0.0          # blips and the arrow have moved since the last look: redraw
	_was_captured = Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = true
	# the game world is hidden behind the map: don't render it (it cost most of each frame)
	get_viewport().disable_3d = true
	_update_camera()


func close() -> void:
	open = false
	_root.visible = false
	_dragging = false
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	get_viewport().disable_3d = false
	get_tree().paused = false
	if _was_captured:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("map") or (open and event.is_action_pressed("ui_cancel")):
		toggle()
		get_viewport().set_input_as_handled()
	elif open and event is InputEventKey and event.pressed and not event.echo:
		var k := (event as InputEventKey).physical_keycode
		if k == KEY_C:
			var p := player.global_position
			_center = Vector2(p.x, p.z)
			_update_camera()
		elif k >= KEY_1 and k < KEY_1 + LAYERS.size():
			var id: String = LAYERS[k - KEY_1][0]
			_set_shown(id, not shown[id])
			get_viewport().set_input_as_handled()


func _on_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom_at(mb.position, 1.0 / 1.15)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom_at(mb.position, 1.15)
		elif mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT:
			_dragging = mb.pressed
	elif event is InputEventMouseMotion and _dragging:
		_center -= (event as InputEventMouseMotion).relative * _m_per_px()
		_update_camera()


func _process(delta: float) -> void:
	if not open:
		return
	if _render_frames > 0:
		_render_frames -= 1
		_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	var v := Vector2(
		float(Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT)) - float(Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT)),
		float(Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN)) - float(Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP)))
	if v != Vector2.ZERO:
		_center += v.normalized() * _size * PAN_SPEED * delta
		_update_camera()
	var z := float(Input.is_physical_key_pressed(KEY_MINUS)) - float(Input.is_physical_key_pressed(KEY_EQUAL) or Input.is_physical_key_pressed(KEY_KP_ADD))
	if z != 0.0:
		_size = clampf(_size * (1.0 + z * 1.5 * delta), ZOOM_MIN, _zoom_max)
		_update_camera()


func _zoom_at(screen: Vector2, k: float) -> void:
	var before := _to_world(screen)
	_size = clampf(_size * k, ZOOM_MIN, _zoom_max)
	_center += before - _to_world(screen)
	_update_camera()


## Moves the view. A pan only shifts the layers; a zoom redraws them (line widths, label
## sizes and which labels fit change with it).
func _update_camera() -> void:
	if _map:
		# keep the island on screen: the view's edge may go at most 200 m past the world's, and
		# a view wider than the world centres on it
		var wr := _map.world_rect().grow(200.0)
		var vs := _root.size if _root.size.y > 0.0 else Vector2(16, 9)
		var half := Vector2(_size * vs.x / vs.y, _size) * 0.5
		for ax in 2:
			var lo := wr.position[ax] + half[ax]
			var hi := wr.end[ax] - half[ax]
			_center[ax] = (wr.position[ax] + wr.end[ax]) * 0.5 if lo > hi else clampf(_center[ax], lo, hi)
	_cam.size = _size
	_cam.global_transform = Transform3D(Basis(Vector3.RIGHT, -PI / 2.0),
		Vector3(_center.x, MinimapGeometry.BASE_Y + 50.0, _center.y))
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	_render_frames = 3
	var mpp := _m_per_px()
	_borders_layer.scale = Vector2.ONE / mpp
	_borders_layer.position = _root.size * 0.5 - _center / mpp
	# labels and blips are drawn a screen width round the reference centre: a longer pan redraws
	var far := ((_center - _ref) / mpp).abs()
	if not is_equal_approx(mpp, _ref_mpp) or far.x > _root.size.x * 0.8 or far.y > _root.size.y * 0.8 + _root.size.x * 0.2:
		_ref = _center
		_ref_mpp = mpp
		_borders_layer.queue_redraw()
		_marks_layer.queue_redraw()
		_overlay.queue_redraw()
	_marks_layer.position = (_ref - _center) / mpp


func _m_per_px() -> float:
	return _size / maxf(1.0, _root.size.y)


func _to_world(s: Vector2) -> Vector2:
	return _center + (s - _root.size * 0.5) * _m_per_px()


## World XZ to a pixel on the marks layer (round the reference centre).
func _to_marks(w: Vector2) -> Vector2:
	return _root.size * 0.5 + (w - _ref) / _ref_mpp


# ------------------------------------------------------------------ drawing --

## Neighbourhood borders, dashed (every other cell edge), GTA map style; in world units, the
## widths set for the current zoom.
func _draw_borders() -> void:
	if not shown.borders or _borders.is_empty() or _ref_mpp <= 0.0:
		return
	_borders_layer.draw_multiline(_borders, Color(0, 0, 0, 0.55), 3.0 * _ref_mpp)
	_borders_layer.draw_multiline(_borders, Color(1, 0.95, 0.8, 0.8), 1.5 * _ref_mpp)


func _draw_marks() -> void:
	if _ref_mpp <= 0.0:
		return
	var taken: Array[Rect2] = []
	var view := Rect2(Vector2.ZERO, _root.size).grow(_root.size.x)   # the pan can bring this much in
	if _map and shown.names:
		# neighbourhood names in the HUD font, the biggest first; a name that would overlap one
		# already drawn is left out (zoomed out, the small districts give way)
		var hf := HudFont.get_font()
		var fs := 26 if _size < 1100.0 else (20 if _size < 2400.0 else 16)
		var ds := _map.districts.duplicate()
		ds.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.get("area", 0.0)) > float(b.get("area", 0.0)))
		for d in ds:
			_label(hf, d.centroid, d.name, fs, Color(1.0, 0.97, 0.88), taken, view)
		var font := ThemeDB.fallback_font
		for pl in _map.places:
			if pl.type in ["islet", "volcano", "bridge"] and not _map.districts.any(func(d: Dictionary) -> bool: return d.name == pl.name):
				_label(font, pl.pos + (Vector2(0, 40) if pl.type == "volcano" else Vector2.ZERO), pl.name, 18 if _size < 2400.0 else 14, Color(0.85, 0.92, 1.0), taken, view)
		if _size < 700.0:
			for sp in _map.spots:
				_label(font, sp.pos, sp.name, 13, Color(1, 1, 1, 0.85), taken, view)
	# blips: small ones under the landmarks, smaller still zoomed out
	var k := 0.85 if _size < 1500.0 else 0.65
	if shown.vehicles:
		for n in get_tree().get_nodes_in_group("vehicles"):
			var v := n as Vehicle
			if v and v.driver == null and not v.is_wrecked():
				_blip(v.global_position, "car", k * 0.8, view)
	if shown.weapons or shown.pickups:
		for n in get_tree().get_nodes_in_group("pickups"):
			var pk := n as Pickup
			if pk == null or not pk.is_available() or pk.kind == "cash":
				continue
			var is_aid := pk.kind == "health" or pk.kind == "armor"
			if (is_aid and shown.pickups) or (not is_aid and shown.weapons):
				_blip(pk.global_position, pk.kind if is_aid else "weapon", k * 0.8, view)
	if shown.landmarks:
		for b in get_tree().get_nodes_in_group("map_blip"):
			var n3 := b as Node3D
			Minimap.draw_icon(_marks_layer, _to_marks(Vector2(n3.global_position.x, n3.global_position.z)), String(n3.get_meta("blip", "")), 1.2)
	# player arrow, pointing where the character faces (north up)
	var p := player.global_position
	var f := -player.model.global_basis.z
	var ang := atan2(f.x, -f.z)
	var at := _to_marks(Vector2(p.x, p.z))
	var shape := PackedVector2Array([Vector2(0, -14), Vector2(10, 11), Vector2(0, 5), Vector2(-10, 11)])
	var outline := PackedVector2Array()
	var fill := PackedVector2Array()
	for v in shape:
		outline.append(at + (v * 1.35 + Vector2(0, -0.5)).rotated(ang))
		fill.append(at + v.rotated(ang))
	_marks_layer.draw_colored_polygon(outline, Color.BLACK)
	_marks_layer.draw_colored_polygon(fill, Color(0.96, 0.96, 0.96))


func _blip(world: Vector3, kind: String, k: float, view: Rect2) -> void:
	var s := _to_marks(Vector2(world.x, world.z))
	if view.has_point(s):
		draw_blip(_marks_layer, s, kind, k)


func _draw_overlay() -> void:
	var font := ThemeDB.fallback_font
	# scale bar: the longest round length up to about 160 px
	var mpp := _m_per_px()
	var bar_m := 50.0
	for m in [50.0, 100.0, 250.0, 500.0, 1000.0, 2000.0]:
		if m / mpp <= 160.0:
			bar_m = m
	var bar_px := bar_m / mpp
	var o := Vector2(30, _root.size.y - 40)
	var txt := "%d m" % bar_m if bar_m < 1000.0 else "%d km" % int(bar_m / 1000.0)
	_overlay.draw_rect(Rect2(o - Vector2(2, 2), Vector2(bar_px + 4, 10)), Color.BLACK)
	_overlay.draw_rect(Rect2(o, Vector2(bar_px, 6)), Color.WHITE)
	_overlay.draw_string_outline(font, o + Vector2(0, -8), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, 5, Color.BLACK)
	_overlay.draw_string(font, o + Vector2(0, -8), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color.WHITE)
	_overlay.draw_string_outline(font, Vector2(_root.size.x - 50, 50), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 28, 6, Color.BLACK)
	_overlay.draw_string(font, Vector2(_root.size.x - 50, 50), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 28, Color.WHITE)


func _label(font: Font, world_pos: Vector2, text: String, fs: int, col: Color, taken: Array[Rect2], view: Rect2) -> void:
	var s := _to_marks(world_pos)
	if not view.has_point(s):
		return
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var r := Rect2(s - Vector2(w * 0.5, fs * 0.8), Vector2(w, fs)).grow(3.0)
	for t in taken:
		if t.intersects(r):
			return
	taken.append(r)
	_marks_layer.draw_string_outline(font, s - Vector2(w * 0.5, 0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 7, Color(0, 0, 0, 0.9))
	_marks_layer.draw_string(font, s - Vector2(w * 0.5, 0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


## Big map blips for things that aren't landmarks: a parked vehicle (car seen from above), a
## weapon pickup (pistol), health (heart), armour (shield). Radius 9·k plus the outline.
static func draw_blip(ci: CanvasItem, at: Vector2, kind: String, k: float) -> void:
	var r := 9.0 * k
	var fill: Color = {"car": Color(0.35, 0.38, 0.45), "weapon": Color(0.85, 0.45, 0.08),
		"health": Color(0.80, 0.12, 0.22), "armor": Color(0.25, 0.45, 0.75)}.get(kind, Color(0.2, 0.55, 0.25))
	if kind not in ["car", "weapon", "health", "armor"]:
		Minimap.draw_icon(ci, at, kind, k)
		return
	ci.draw_circle(at, r + 1.5, Color(0, 0, 0, 0.8))
	ci.draw_circle(at, r, fill)
	var w := Color.WHITE
	match kind:
		"car":   # body from above, with a darker windscreen
			ci.draw_rect(Rect2(at + Vector2(-r * 0.32, -r * 0.62), Vector2(r * 0.64, r * 1.24)), w)
			ci.draw_rect(Rect2(at + Vector2(-r * 0.24, -r * 0.3), Vector2(r * 0.48, r * 0.22)), fill)
		"weapon":   # pistol, side on
			ci.draw_rect(Rect2(at + Vector2(-r * 0.6, -r * 0.32), Vector2(r * 1.15, r * 0.3)), w)
			ci.draw_colored_polygon(PackedVector2Array([at + Vector2(-r * 0.05, -r * 0.05), at + Vector2(r * 0.3, -r * 0.05),
				at + Vector2(r * 0.12, r * 0.6), at + Vector2(-r * 0.2, r * 0.6)]), w)
		"health":   # heart
			ci.draw_circle(at + Vector2(-r * 0.24, -r * 0.14), r * 0.28, w)
			ci.draw_circle(at + Vector2(r * 0.24, -r * 0.14), r * 0.28, w)
			ci.draw_colored_polygon(PackedVector2Array([at + Vector2(-r * 0.5, -r * 0.04), at + Vector2(r * 0.5, -r * 0.04),
				at + Vector2(0, r * 0.58)]), w)
		"armor":   # shield
			ci.draw_colored_polygon(PackedVector2Array([at + Vector2(-r * 0.48, -r * 0.52), at + Vector2(r * 0.48, -r * 0.52),
				at + Vector2(r * 0.44, r * 0.08), at + Vector2(0, r * 0.62), at + Vector2(-r * 0.44, r * 0.08)]), w)


## Cell edges where the neighbourhood changes, as world-space segments; every other one is
## dropped so the line reads as dashed. Built once, on a worker thread.
static func _district_borders(map: MapData) -> PackedVector2Array:
	var out := PackedVector2Array()
	var m := map.district_mask
	if m.is_empty():
		return out
	var h := map.step * 0.5
	var cols := map.cols
	for r in map.rows - 1:
		for c in cols - 1:
			var i := r * cols + c
			var v := m[i]
			if v == 0:
				continue
			var p := map.origin + Vector2(c, r) * map.step
			var right := m[i + 1]
			if right != 0 and right != v and r % 3 != 0:
				out.append(p + Vector2(h, -h))
				out.append(p + Vector2(h, h))
			var down := m[i + cols]
			if down != 0 and down != v and c % 3 != 0:
				out.append(p + Vector2(-h, h))
				out.append(p + Vector2(h, h))
	return out
