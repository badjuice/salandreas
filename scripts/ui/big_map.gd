class_name BigMap
extends CanvasLayer
## Full-screen map on M, like the pause map in GTA San Andreas. It uses the same flat
## minimap geometry (render layer 20), seen from straight above with north up. The game
## pauses while it is open.
##   M or Esc close · mouse wheel or +/- zoom · drag or WASD/arrows pan · C centres on the player
## Shows the player arrow, the blips (police, hospital, fire station, port, stadium) and
## place names (districts, the islets, the bridge).

const LAYER := 1 << 19
const ZOOM_MIN := 80.0          # metres shown top to bottom
const ZOOM_MAX := 1800.0
const PAN_SPEED := 0.8          # screen heights per second with the keys

static var open := false        # read by the camera rig: clicks don't recapture the mouse

var main: Node3D
var player: Player
var _root: Control
var _viewport: SubViewport
var _cam: Camera3D
var _overlay: Control
var _map: MapData
var _borders := PackedVector2Array()   # neighbourhood borders, world XZ segment pairs
var _center := Vector2.ZERO     # world x, z at the middle of the screen
var _size := 500.0
var _dragging := false
var _was_captured := false


func setup(p_main: Node3D) -> void:
	main = p_main
	player = main.get_node("Player")


func _ready() -> void:
	layer = 60
	process_mode = Node.PROCESS_MODE_ALWAYS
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
	_overlay = Control.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.draw.connect(_draw_overlay)
	_root.add_child(_overlay)
	var hint := Label.new()
	hint.text = "M close  ·  wheel zoom  ·  drag / WASD pan  ·  C centre on player"
	hint.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hint.offset_top = -40
	hint.offset_left = -300
	hint.offset_right = 300
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_color_override("font_outline_color", Color.BLACK)
	hint.add_theme_constant_override("outline_size", 5)
	_root.add_child(hint)
	_root.gui_input.connect(_on_gui_input)


func toggle() -> void:
	if open:
		close()
	else:
		show_map()


func show_map() -> void:
	if DevMenu.open:
		return
	if _map == null:
		_map = MapData.new()
		_map.load_dir("res://data/espargos")
		_borders = _district_borders(_map)
	open = true
	_root.visible = true
	_viewport.size = get_viewport().get_visible_rect().size
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var p := player.global_position
	_center = Vector2(p.x, p.z)
	_size = 500.0
	_was_captured = Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = true
	_update_camera()


func close() -> void:
	open = false
	_root.visible = false
	_dragging = false
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	get_tree().paused = false
	if _was_captured:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("map") or (open and event.is_action_pressed("ui_cancel")):
		toggle()
		get_viewport().set_input_as_handled()
	elif open and event is InputEventKey and event.pressed and event.physical_keycode == KEY_C:
		var p := player.global_position
		_center = Vector2(p.x, p.z)
		_update_camera()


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
	var v := Vector2(
		float(Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT)) - float(Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT)),
		float(Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN)) - float(Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP)))
	if v != Vector2.ZERO:
		_center += v.normalized() * _size * PAN_SPEED * delta
		_update_camera()
	var z := float(Input.is_physical_key_pressed(KEY_MINUS)) - float(Input.is_physical_key_pressed(KEY_EQUAL) or Input.is_physical_key_pressed(KEY_KP_ADD))
	if z != 0.0:
		_size = clampf(_size * (1.0 + z * 1.5 * delta), ZOOM_MIN, ZOOM_MAX)
		_update_camera()


func _zoom_at(screen: Vector2, k: float) -> void:
	var before := _to_world(screen)
	_size = clampf(_size * k, ZOOM_MIN, ZOOM_MAX)
	_center += before - _to_world(screen)
	_update_camera()


func _update_camera() -> void:
	if _map:
		var lo := _map.origin - Vector2(200, 200)
		var hi := _map.origin + _map.size + Vector2(200, 200)
		_center = _center.clamp(lo, hi)
	_cam.size = _size
	_cam.global_transform = Transform3D(Basis(Vector3.RIGHT, -PI / 2.0),
		Vector3(_center.x, MinimapGeometry.BASE_Y + 50.0, _center.y))
	_overlay.queue_redraw()


func _m_per_px() -> float:
	return _size / maxf(1.0, _root.size.y)


func _to_screen(w: Vector2) -> Vector2:
	return _root.size * 0.5 + (w - _center) / _m_per_px()


func _to_world(s: Vector2) -> Vector2:
	return _center + (s - _root.size * 0.5) * _m_per_px()


func _draw_overlay() -> void:
	var font := ThemeDB.fallback_font
	if _map:
		# neighbourhood borders, dashed (every other cell edge), GTA map style
		if not _borders.is_empty():
			var segs := PackedVector2Array()
			segs.resize(_borders.size())
			for i in _borders.size():
				segs[i] = _to_screen(_borders[i])
			_overlay.draw_multiline(segs, Color(0, 0, 0, 0.55), 3.0)
			_overlay.draw_multiline(segs, Color(1, 0.95, 0.8, 0.8), 1.5)
		# neighbourhood names in the HUD font; local names (islets, summit, bridge) too
		var hf := HudFont.get_font()
		for d in _map.districts:
			_label(hf, d.centroid, d.name, 26 if _size < 1100.0 else 20, Color(1.0, 0.97, 0.88))
		for pl in _map.places:
			if pl.type in ["islet", "volcano", "bridge"] and not _map.districts.any(func(d: Dictionary) -> bool: return d.name == pl.name):
				_label(font, pl.pos + (Vector2(0, 40) if pl.type == "volcano" else Vector2.ZERO), pl.name, 18, Color(0.85, 0.92, 1.0))
		if _size < 700.0:
			for sp in _map.spots:
				_label(font, sp.pos, sp.name, 13, Color(1, 1, 1, 0.85))
	for b in get_tree().get_nodes_in_group("map_blip"):
		var n := b as Node3D
		Minimap.draw_icon(_overlay, _to_screen(Vector2(n.global_position.x, n.global_position.z)), String(n.get_meta("blip", "")), 1.2)
	# player arrow, pointing where the character faces (north up)
	var p := player.global_position
	var f := -player.model.global_basis.z
	var ang := atan2(f.x, -f.z)
	var at := _to_screen(Vector2(p.x, p.z))
	var shape := PackedVector2Array([Vector2(0, -14), Vector2(10, 11), Vector2(0, 5), Vector2(-10, 11)])
	var outline := PackedVector2Array()
	var fill := PackedVector2Array()
	for v in shape:
		outline.append(at + (v * 1.35 + Vector2(0, -0.5)).rotated(ang))
		fill.append(at + v.rotated(ang))
	_overlay.draw_colored_polygon(outline, Color.BLACK)
	_overlay.draw_colored_polygon(fill, Color(0.96, 0.96, 0.96))
	# scale bar
	var bar_m := 100.0 if _size < 900.0 else 250.0
	var bar_px := bar_m / _m_per_px()
	var o := Vector2(30, _root.size.y - 40)
	_overlay.draw_rect(Rect2(o - Vector2(2, 2), Vector2(bar_px + 4, 10)), Color.BLACK)
	_overlay.draw_rect(Rect2(o, Vector2(bar_px, 6)), Color.WHITE)
	_overlay.draw_string_outline(font, o + Vector2(0, -8), "%d m" % bar_m, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, 5, Color.BLACK)
	_overlay.draw_string(font, o + Vector2(0, -8), "%d m" % bar_m, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color.WHITE)
	_overlay.draw_string_outline(font, Vector2(_root.size.x - 50, 50), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 28, 6, Color.BLACK)
	_overlay.draw_string(font, Vector2(_root.size.x - 50, 50), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 28, Color.WHITE)


func _label(font: Font, world_pos: Vector2, text: String, fs: int, col: Color) -> void:
	var s := _to_screen(world_pos)
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	_overlay.draw_string_outline(font, s - Vector2(w * 0.5, 0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 7, Color(0, 0, 0, 0.9))
	_overlay.draw_string(font, s - Vector2(w * 0.5, 0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


## Cell edges where the neighbourhood changes, as world-space segments; every other one is
## dropped so the line reads as dashed.
static func _district_borders(map: MapData) -> PackedVector2Array:
	var out := PackedVector2Array()
	var m := map.district_mask
	if m.is_empty():
		return out
	var h := map.step * 0.5
	for r in map.rows - 1:
		for c in map.cols - 1:
			var v := m[r * map.cols + c]
			if v == 0:
				continue
			var p := map.origin + Vector2(c, r) * map.step
			var right := m[r * map.cols + c + 1]
			if right != 0 and right != v and r % 3 != 0:
				out.append(p + Vector2(h, -h))
				out.append(p + Vector2(h, h))
			var down := m[(r + 1) * map.cols + c]
			if down != 0 and down != v and c % 3 != 0:
				out.append(p + Vector2(-h, h))
				out.append(p + Vector2(h, h))
	return out
