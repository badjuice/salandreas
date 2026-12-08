class_name DevMenu
extends CanvasLayer
## Developer menu, hidden until Tab is pressed. Tweaks things live, to find the best graphics
## settings and see what costs what:
##   Graphics: sun, shadows, ambient, fog, render distance, detail distance, render scale,
##             anti-aliasing, glow, occlusion culling, vsync, fps cap, debug draw modes
##   Layers:   show/hide each part of the world (terrain, buildings, vegetation, sea life...)
##   Player:   skin (classic or coloured parts), speeds, jump, gravity, camera field of view
##             and mouse sensitivity
##   Cheats:   weapons (all + ammo, drop, infinite ammo),
##             teleports (town, gym, zoo, museum, summit, port, bridge), noclip, infinite
##             air, time scale, HUD values (money, wanted stars, health, armour, god mode, kill)
##   Stats:    fps, frame/process/physics time, draw calls, objects, triangles, video memory
## Graphics settings are saved to user://dev_menu.cfg and loaded on start (not in headless
## runs, so tests always see the defaults). The on-screen stats (right side) can show extra
## render counters.

const CFG_PATH := "user://dev_menu.cfg"

static var open := false      # read by the camera rig: clicks don't recapture the mouse

var main: Node3D
var player: Player
var world: Node3D
var env: Environment
var sun: DirectionalLight3D

var _panel: PanelContainer
var _stats: Label
var _cfg := ConfigFile.new()
var _appliers := {}           # key -> Callable(value) for saved settings
var _controls := {}           # key -> control, to show loaded values
var _vis_scale := 1.0
var _infinite_air := false
var _map: MapData
var _was_captured := false
var _stat_timer := 0.0


func setup(p_main: Node3D) -> void:
	main = p_main
	player = main.get_node("Player")
	world = main.get_node("World")
	env = main.get_node("WorldEnvironment").environment
	sun = main.get_node("Sun")


func _ready() -> void:
	layer = 50
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	_panel.visible = false
	if DisplayServer.get_name() != "headless" and _cfg.load(CFG_PATH) == OK:
		for key in _cfg.get_section_keys("graphics"):
			if _appliers.has(key):
				var v: Variant = _cfg.get_value("graphics", key)
				_appliers[key].call(v)
				_show_value(key, v)


## _input, not _unhandled_input: a focused control in the menu would take Tab for focus
## navigation first. Tab only opens and closes the menu.
func _input(event: InputEvent) -> void:
	if event.is_action_pressed("dev_menu") and not BigMap.open:
		toggle()
		get_viewport().set_input_as_handled()
	elif _panel.visible and event is InputEventKey and (event as InputEventKey).keycode == KEY_TAB:
		get_viewport().set_input_as_handled()      # no Tab focus moves (Shift+Tab neither)


func toggle() -> void:
	_panel.visible = not _panel.visible
	open = _panel.visible
	player.input_enabled = not _panel.visible
	if not _panel.visible:
		var f := get_viewport().gui_get_focus_owner()
		if f:
			f.release_focus()
	if _panel.visible:
		_was_captured = Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif _was_captured:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func is_open() -> bool:
	return _panel.visible


func _process(delta: float) -> void:
	if _infinite_air:
		player.oxygen = player.max_oxygen
	_stat_timer -= delta
	if _stat_timer <= 0.0 and _panel.visible:
		_stat_timer = 0.25
		var t := _stats_text()
		_stats.text = t


# --- building the UI --------------------------------------------------------------------

func _build() -> void:
	_panel = PanelContainer.new()
	_panel.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	_panel.offset_left = 12
	_panel.offset_top = 12
	_panel.offset_bottom = -12
	_panel.custom_minimum_size = Vector2(430, 0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.08, 0.09, 0.9)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(10)
	_panel.add_theme_stylebox_override("panel", sb)
	add_child(_panel)
	var vb := VBoxContainer.new()
	_panel.add_child(vb)
	var title := Label.new()
	title.text = "DEV MENU  (Tab to close)"
	title.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35))
	vb.add_child(title)
	var tabs := TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(tabs)
	_graphics_tab(_tab(tabs, "Graphics"))
	_layers_tab(_tab(tabs, "Layers"))
	_player_tab(_tab(tabs, "Player"))
	_cheats_tab(_tab(tabs, "Cheats"))
	_stats_tab(_tab(tabs, "Stats"))


func _tab(tabs: TabContainer, name: String) -> VBoxContainer:
	var sc := ScrollContainer.new()
	sc.name = name
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(sc)
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(vb)
	return vb


func _header(parent: Control, text: String) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", Color(0.6, 0.9, 1.0))
	parent.add_child(l)


func _row(parent: Control, text: String) -> HBoxContainer:
	var hb := HBoxContainer.new()
	var l := Label.new()
	l.text = text
	l.custom_minimum_size.x = 150
	hb.add_child(l)
	parent.add_child(hb)
	return hb


## Slider with a value label. `key` (graphics only) saves it to the config file.
func _slider(parent: Control, text: String, lo: float, hi: float, step: float, value: float,
		apply: Callable, key := "", fmt := "%.2f") -> HSlider:
	var hb := _row(parent, text)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = value
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.custom_minimum_size.x = 160
	var vl := Label.new()
	vl.custom_minimum_size.x = 60
	vl.text = fmt % value
	s.value_changed.connect(func(v: float) -> void:
		vl.text = fmt % v
		apply.call(v)
		_save(key, v))
	hb.add_child(s)
	hb.add_child(vl)
	_register(key, s, func(v: Variant) -> void: apply.call(float(v)))
	return s


func _check(parent: Control, text: String, value: bool, apply: Callable, key := "") -> CheckButton:
	var c := CheckButton.new()      # a switch: readable on the dark panel whether on or off
	c.text = text
	c.button_pressed = value
	c.toggled.connect(func(on: bool) -> void:
		apply.call(on)
		_save(key, on))
	parent.add_child(c)
	_register(key, c, func(v: Variant) -> void: apply.call(bool(v)))
	return c


func _option(parent: Control, text: String, items: Array, index: int, apply: Callable, key := "") -> OptionButton:
	var hb := _row(parent, text)
	var o := OptionButton.new()
	for it in items:
		o.add_item(String(it))
	o.select(index)
	o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	o.item_selected.connect(func(i: int) -> void:
		apply.call(i)
		_save(key, i))
	hb.add_child(o)
	_register(key, o, func(v: Variant) -> void: apply.call(int(v)))
	return o


func _button(parent: Control, text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(action)
	parent.add_child(b)
	return b


func _register(key: String, control: Control, applier: Callable) -> void:
	if key == "":
		return
	_appliers[key] = applier
	_controls[key] = control


func _save(key: String, v: Variant) -> void:
	if key == "":
		return
	_cfg.set_value("graphics", key, v)
	_cfg.save(CFG_PATH)


func _show_value(key: String, v: Variant) -> void:
	var c: Control = _controls.get(key)
	if c is HSlider:
		(c as HSlider).set_value_no_signal(float(v))
		# refresh the value label next to it
		var vl := c.get_parent().get_child(2) as Label
		vl.text = "%.2f" % float(v)
	elif c is CheckButton:
		(c as CheckButton).set_pressed_no_signal(bool(v))
	elif c is OptionButton:
		(c as OptionButton).select(int(v))


# --- tabs ---------------------------------------------------------------------------------

func _graphics_tab(t: VBoxContainer) -> void:
	var vp := get_viewport()
	var cam_far := player.camera_rig.camera.far if player.camera_rig else 4000.0
	_header(t, "Lighting")
	_check(t, "Sun light", sun.visible, func(on: bool) -> void: sun.visible = on, "sun")
	_check(t, "Sun shadows", sun.shadow_enabled, func(on: bool) -> void: sun.shadow_enabled = on, "shadows")
	_slider(t, "Shadow distance", 20, 500, 10, sun.directional_shadow_max_distance,
		func(v: float) -> void: sun.directional_shadow_max_distance = v, "shadow_dist", "%.0f m")
	_option(t, "Shadow splits", ["1 (orthogonal)", "2", "4"], [0, 1, 2][sun.directional_shadow_mode],
		func(i: int) -> void: sun.directional_shadow_mode = [DirectionalLight3D.SHADOW_ORTHOGONAL,
			DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS, DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS][i], "shadow_splits")
	_option(t, "Shadow map size", ["1024", "2048", "4096", "8192"], 2,
		func(i: int) -> void: RenderingServer.directional_shadow_atlas_set_size([1024, 2048, 4096, 8192][i], true), "shadow_size")
	_slider(t, "Sun energy", 0, 3, 0.05, sun.light_energy, func(v: float) -> void: sun.light_energy = v, "sun_energy")
	_slider(t, "Ambient energy", 0, 3, 0.05, env.ambient_light_energy, func(v: float) -> void: env.ambient_light_energy = v, "ambient")
	_check(t, "Glow", env.glow_enabled, func(on: bool) -> void: env.glow_enabled = on, "glow")
	_header(t, "Distance and fog")
	_check(t, "Fog", env.fog_enabled, func(on: bool) -> void: env.fog_enabled = on, "fog")
	_slider(t, "Fog thickness", 0.0, 1.0, 0.01, env.fog_density, func(v: float) -> void:
		env.fog_density = v
		main.set("_fog", main.get("_fog").merged({"density": v}, true)), "fog_max", "%.2f")
	_slider(t, "Fog start", 0, 400, 10, env.fog_depth_begin, func(v: float) -> void: env.fog_depth_begin = v, "fog_start", "%.0f m")
	_slider(t, "Fog curve", 0.3, 4.0, 0.05, env.fog_depth_curve, func(v: float) -> void: env.fog_depth_curve = v, "fog_curve", "%.2f")
	_slider(t, "Render distance", 150, 2000, 10, cam_far, func(v: float) -> void:
		main.set_view_distance(v), "view_distance", "%.0f m")
	_slider(t, "Detail distance ×", 0.25, 3.0, 0.05, 1.0, _set_detail_distance, "detail", "%.2f")
	_slider(t, "Mesh LOD bias", 0.0, 8.0, 0.25, vp.mesh_lod_threshold, func(v: float) -> void: vp.mesh_lod_threshold = v, "lod", "%.2f")
	_header(t, "Quality")
	_slider(t, "Render scale", 0.33, 1.0, 0.01, vp.scaling_3d_scale, func(v: float) -> void: vp.scaling_3d_scale = v, "scale", "%.2f")
	_option(t, "Upscaler", ["Bilinear", "FSR 1"], 0 if vp.scaling_3d_mode == Viewport.SCALING_3D_MODE_BILINEAR else 1,
		func(i: int) -> void: vp.scaling_3d_mode = [Viewport.SCALING_3D_MODE_BILINEAR, Viewport.SCALING_3D_MODE_FSR][i], "upscaler")
	_option(t, "MSAA", ["Off", "2×", "4×"], [0, 1, 2][mini(vp.msaa_3d, 2)],
		func(i: int) -> void: vp.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][i], "msaa")
	_check(t, "FXAA", vp.screen_space_aa == Viewport.SCREEN_SPACE_AA_FXAA,
		func(on: bool) -> void: vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if on else Viewport.SCREEN_SPACE_AA_DISABLED, "fxaa")
	_option(t, "Texture filter", ["Bilinear", "Anisotropic 4×", "Anisotropic 16×"], 1,
		func(i: int) -> void: vp.anisotropic_filtering_level = [Viewport.ANISOTROPY_DISABLED, Viewport.ANISOTROPY_4X, Viewport.ANISOTROPY_16X][i], "aniso")
	_check(t, "Occlusion culling", vp.use_occlusion_culling, func(on: bool) -> void: vp.use_occlusion_culling = on, "occlusion")
	_header(t, "Frame rate")
	_check(t, "VSync", DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED,
		func(on: bool) -> void: DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if on else DisplayServer.VSYNC_DISABLED), "vsync")
	_option(t, "FPS cap", ["None", "30", "60", "120"], 0,
		func(i: int) -> void: Engine.max_fps = [0, 30, 60, 120][i], "fps_cap")
	_header(t, "Debug view")
	_option(t, "Draw mode", ["Normal", "Unshaded", "Lighting only", "Overdraw", "Wireframe"], 0,
		func(i: int) -> void:
			if i == 4:
				RenderingServer.set_debug_generate_wireframes(true)
			vp.debug_draw = [Viewport.DEBUG_DRAW_DISABLED, Viewport.DEBUG_DRAW_UNSHADED, Viewport.DEBUG_DRAW_LIGHTING,
				Viewport.DEBUG_DRAW_OVERDRAW, Viewport.DEBUG_DRAW_WIREFRAME][i])
	_button(t, "Reset graphics to defaults (restart)", func() -> void:
		DirAccess.remove_absolute(CFG_PATH)
		get_tree().reload_current_scene())


func _layers_tab(t: VBoxContainer) -> void:
	_header(t, "World parts (hide one to see what it costs in Stats)")
	for c in world.get_children():
		if c is Node3D and c.name not in ["LocationInfo", "MapBounds", "PlayerSpawn", "MinimapGeometry"]:
			var n := c as Node3D
			_check(t, String(n.name), n.visible, func(on: bool) -> void: n.visible = on)
	var tm := main.get_node_or_null("Traffic") as TrafficManager
	if tm:
		_header(t, "Traffic and people")
		_check(t, "Traffic and pedestrians spawn", tm.enabled, func(on: bool) -> void: tm.enabled = on, "traffic")
		_slider(t, "Cars", 0, 20, 1, tm.max_cars, func(v: float) -> void: tm.max_cars = int(v), "traffic_cars", "%d")
		_slider(t, "Pedestrians", 0, 40, 1, tm.max_peds, func(v: float) -> void: tm.max_peds = int(v), "traffic_peds", "%d")
	_header(t, "Details")
	_check(t, "Roof details (tanks, huts, rebar)", true, func(on: bool) -> void:
		for n in world.find_children("RoofDetails*", "", true, false):
			(n as Node3D).visible = on)
	_check(t, "Text labels and signs", true, func(on: bool) -> void:
		for n in world.find_children("*", "Label3D", true, false):
			(n as Node3D).visible = on)
	_check(t, "Player", true, func(on: bool) -> void: player.model.visible = on)
	_check(t, "HUD", true, func(on: bool) -> void:
		# the whole layer: showing each child again would also show the ones that are meant to be
		# hidden right now (the WASTED screen, the speedometer on foot...)
		var hud := main.get_node("HUD")
		if hud is CanvasLayer:
			(hud as CanvasLayer).visible = on
		elif hud is CanvasItem:
			(hud as CanvasItem).visible = on)
	_check(t, "Minimap rendering", true, func(on: bool) -> void:
		var vpn := main.get_node_or_null("HUD/Minimap/SubViewport") as SubViewport
		if vpn:
			vpn.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED)


func _player_tab(t: VBoxContainer) -> void:
	_header(t, "Look")
	_option(t, "Skin", ["Classic", "Colours (parts in colour, grey joints)"], 0,
		func(i: int) -> void: player.set_skin("colours" if i == 1 else "classic"), "skin")
	_header(t, "Movement (not saved; edit player.gd to keep)")
	for spec in [["Walk speed", "walk_speed", 0.5, 5.0], ["Jog speed", "jog_speed", 2.0, 14.0],
			["Sprint speed", "sprint_speed", 4.0, 20.0], ["Crouch speed", "crouch_speed", 0.5, 5.0],
			["Acceleration", "ground_accel", 5.0, 120.0], ["Jump height", "jump_height", 0.3, 4.0],
			["Rise gravity ×", "rise_gravity_scale", 0.5, 4.0], ["Fall gravity ×", "fall_gravity_scale", 0.5, 5.0],
			["Shimmy speed", "shimmy_speed", 0.3, 3.0], ["Swim speed", "swim_speed", 1.0, 8.0]]:
		var prop: String = spec[1]
		_slider(t, spec[0], spec[2], spec[3], 0.1, float(player.get(prop)),
			func(v: float) -> void: player.set(prop, v), "", "%.1f")
	_header(t, "Camera")
	var rig := player.camera_rig
	_slider(t, "Field of view", 50, 100, 1, rig.base_fov, func(v: float) -> void:
		rig.sprint_fov = v + (rig.sprint_fov - rig.base_fov)
		rig.base_fov = v, "fov", "%.0f°")
	_slider(t, "Mouse sensitivity", 0.0005, 0.008, 0.0001, rig.mouse_sensitivity,
		func(v: float) -> void: rig.mouse_sensitivity = v, "mouse", "%.4f")


func _cheats_tab(t: VBoxContainer) -> void:
	_header(t, "Teleport")
	var places := [["Town (spawn)", "spawn"], ["Gym islet", "gym"], ["Zoo islet", "zoo"], ["Museum islet", "museum"],
		["Shooting range", "range"], ["Morro Curral summit", "summit"], ["Fishing port", "port"], ["Suspension bridge", "bridge"], ["Under water (fish)", "fish"]]
	var grid := GridContainer.new()
	grid.columns = 2
	t.add_child(grid)
	for p in places:
		var where: String = p[1]
		var b := _button(grid, p[0], func() -> void: teleport_to(where))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_header(t, "Movement")
	_check(t, "Noclip / fly (WASD, Space up, C down, Shift fast)", false, func(on: bool) -> void: player.set_noclip(on))
	_slider(t, "Fly speed", 5, 100, 1, player.noclip_speed, func(v: float) -> void: player.noclip_speed = v, "", "%.0f m/s")
	_check(t, "Infinite air under water", false, func(on: bool) -> void: _infinite_air = on)
	_slider(t, "Time scale", 0.1, 3.0, 0.05, 1.0, func(v: float) -> void: Engine.time_scale = v, "", "%.2f×")
	_header(t, "HUD")
	var st := player.stats
	_slider(t, "Health", 0, 100, 1, st.health, func(v: float) -> void: st.set_health(maxf(v, 1.0)), "", "%.0f")
	_slider(t, "Armour", 0, 100, 1, st.armor, func(v: float) -> void: st.set_armor(v), "", "%.0f")
	_slider(t, "Wanted level", 0, 5, 1, st.wanted, func(v: float) -> void: st.set_wanted(int(v)), "", "%.0f ★")
	var row := HBoxContainer.new()
	t.add_child(row)
	_button(row, "+$1000", func() -> void: st.add_money(1000))
	_button(row, "+$100k", func() -> void: st.add_money(100000))
	_button(row, "-$500", func() -> void: st.add_money(-500))
	_button(row, "Hurt 20", func() -> void: st.damage(20.0))
	_button(row, "Kill", func() -> void: st.set_health(0.0))
	_check(t, "God mode (no damage)", false, func(on: bool) -> void: st.god_mode = on)
	_header(t, "Weapons")
	var wr := HBoxContainer.new()
	t.add_child(wr)
	_button(wr, "All weapons + ammo", func() -> void:
		for id: String in WeaponCatalog.ordered():
			if WeaponCatalog.is_held(id):
				st.give_weapon(id, int(WeaponCatalog.get_spec(id).pickup) * 3))
	_button(wr, "Drop all", func() -> void: st.clear_weapons())
	_check(t, "Infinite ammo (no reloads)", false, func(on: bool) -> void:
		st.infinite_ammo = on
		st.ammo_changed.emit(st.weapon))
	_header(t, "Vehicles")
	var vg := GridContainer.new()
	vg.columns = 2
	t.add_child(vg)
	for id: String in VehicleCatalog.IDS:
		var vid := id
		var b := _button(vg, "Spawn " + VehicleCatalog.title(id), func() -> void: main.call("spawn_vehicle_near_player", vid))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL


func _stats_tab(t: VBoxContainer) -> void:
	_stats = Label.new()
	_stats.add_theme_font_size_override("font_size", 14)
	t.add_child(_stats)
	_check(t, "Extra render counters in the on-screen stats", false, func(on: bool) -> void:
		if main.stats_panel: main.stats_panel.extra = on, "overlay")
	var tip := Label.new()
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip.custom_minimum_size.x = 380
	tip.modulate = Color(1, 1, 1, 0.7)
	tip.text = "GPU-bound when the frame time is much higher than process + physics time. " + \
		"Lower render scale to test fill rate: if fps goes up a lot, the GPU is shading too " + \
		"many pixels (fog, sea, overdraw). Hide layers to see what each part costs."
	t.add_child(tip)


func _stats_text() -> String:
	var fps := Engine.get_frames_per_second()
	var lines := [
		"%d fps   %.1f ms/frame" % [fps, 1000.0 / maxf(1.0, fps)],
		"process %.1f ms   physics %.1f ms" % [Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
			Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0],
		"draw calls %d   objects %d" % [Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)],
		"triangles %.0fk" % (Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000.0),
		"video memory %.0f MB   textures %.0f MB" % [Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
			Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0],
		"nodes %d   physics bodies %d" % [Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
			Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS)],
		"render %d×%d at scale %.2f" % [get_viewport().get_visible_rect().size.x, get_viewport().get_visible_rect().size.y,
			get_viewport().scaling_3d_scale],
	]
	return "\n".join(lines)


# --- actions ------------------------------------------------------------------------------

## Scales every visibility range in the world (vegetation, signs, roof details, sea life...).
func _set_detail_distance(k: float) -> void:
	_vis_scale = k
	for n in world.find_children("*", "GeometryInstance3D", true, false):
		var g := n as GeometryInstance3D
		if not g.has_meta("vis_end0"):
			if g.visibility_range_end <= 0.0:
				continue
			g.set_meta("vis_end0", g.visibility_range_end)
			g.set_meta("vis_margin0", g.visibility_range_end_margin)
		g.visibility_range_end = float(g.get_meta("vis_end0")) * k
		g.visibility_range_end_margin = float(g.get_meta("vis_margin0")) * k


func teleport_to(where: String) -> void:
	if _map == null:
		_map = MapData.new()
		_map.load_dir("res://data/espargos")
	var pos := Vector3.INF
	var yaw := 0.0
	match where:
		"spawn":
			var sp := world.get_node_or_null("PlayerSpawn") as Marker3D
			if sp:
				pos = sp.global_position
				yaw = sp.global_rotation.y
		"range":
			var t := GymBuilder.spawn_of(_map, "range")
			pos = Vector3(t.x, t.y, t.z)
			yaw = t.w
		"gym", "zoo", "museum":
			var isl := _map.island(where)
			if not isl.is_empty():
				var c: Vector2 = isl.center
				var h := _map.island_flat_half(isl)
				pos = Vector3(c.x, isl.plateau, c.y + h.y - 4.0)
		"summit":
			for b in _map.buildings:
				if b.kind == "tower":
					var c: Vector2 = b.center
					pos = Vector3(c.x + 12.0, _map.height_at(c.x + 12.0, c.y), c.y)
		"port":
			if not _map.port.is_empty():
				var q: Vector2 = _map.port.quay_mid - _map.port.normal * 6.0
				pos = Vector3(q.x, _map.height_at(q.x, q.y), q.y)
				yaw = atan2(-_map.port.normal.x, -_map.port.normal.y)
		"bridge":
			if not _map.bridges.is_empty():
				var br: Dictionary = _map.bridges[0]
				pos = br.a.lerp(br.b, 0.5) + Vector3(0, 6.0, 0)
				var d: Vector3 = br.b - br.a
				yaw = atan2(-d.x, -d.z)
		"fish":
			for n in world.find_children("Fish_*", "", true, false):
				pos = (n as Node3D).global_position + Vector3(0, 0, 5)
				break
	if pos == Vector3.INF:
		return
	player.teleport(pos + Vector3.UP * 0.3, yaw)
