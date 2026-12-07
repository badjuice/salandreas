class_name StatsPanel
extends Label
## Debug stats on the right, one per line, under the HUD: version, fps, frame time, CPU %
## (this process, from /proc/self/stat on Linux), RAM (resident set size), VRAM, draw calls,
## triangles, position, speed, state and neighbourhood. F1 hides it with the help panel.

var player: Player
var info: LocationInfo
var extra := false              # dev menu: more render counters
var _poll := 0.0
var _cpu_last := -1.0
var _cpu_time := 0.0
var _cpu := -1.0
var _ticks := 100.0             # USER_HZ, 100 on every mainstream Linux


func setup(p: Player, location: LocationInfo) -> void:
	player = p
	info = location


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_TOP_RIGHT)
	offset_left = -320.0
	offset_right = -26.0
	offset_top = 150.0
	horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_theme_font_size_override("font_size", 14)
	add_theme_color_override("font_color", Color(1, 1, 1, 0.85))
	add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	add_theme_constant_override("outline_size", 4)


func _process(delta: float) -> void:
	if not visible or player == null:
		return
	_poll -= delta
	if _poll > 0.0:
		return
	_poll = 0.25
	_sample_cpu()
	var fps := Engine.get_frames_per_second()
	var p := player.global_position
	var lines := PackedStringArray()
	lines.append("v%s" % ProjectSettings.get_setting("application/config/version", "?"))
	lines.append("%d fps" % fps)
	lines.append("%.1f ms / frame" % (1000.0 / maxf(1.0, fps)))
	if _cpu >= 0.0:
		lines.append("CPU %.0f %%  (%d threads)" % [_cpu, OS.get_processor_count()])
	else:
		lines.append("CPU %.1f ms" % ((Performance.get_monitor(Performance.TIME_PROCESS) +
			Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)) * 1000.0))
	var rss := _rss_mb()
	if rss > 0.0:
		lines.append("RAM %.0f MB" % rss)
	lines.append("RAM (engine) %.0f MB" % (OS.get_static_memory_usage() / 1048576.0))
	lines.append("VRAM %.0f MB" % (Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0))
	lines.append("draw calls %d" % Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	lines.append("triangles %.0fk" % (Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000.0))
	if extra:
		lines.append("objects %d" % Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME))
		lines.append("nodes %d" % Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
		lines.append("physics bodies %d" % Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS))
		lines.append("process %.1f ms" % (Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0))
		lines.append("physics %.1f ms" % (Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0))
	lines.append("pos %.0f, %.1f, %.0f" % [p.x, p.y, p.z])
	var v: Variant = player.get("vehicle")
	if v != null and player.state == Player.State.DRIVE:
		lines.append("%.0f km/h" % ((v as Node).call("speed") * 3.6))
	else:
		lines.append("speed %.1f m/s" % player.horizontal_speed())
	lines.append(String(Player.State.keys()[player.state]).to_lower())
	if info:
		lines.append(info.zone_at(Vector2(p.x, p.z)))
	text = "\n".join(lines)


## Process CPU use since the last sample, as a percentage of one core (like top).
func _sample_cpu() -> void:
	var f := FileAccess.open("/proc/self/stat", FileAccess.READ)
	if f == null:
		return
	var s := f.get_line()     # /proc files report length 0, so read by line
	var parts := s.substr(s.rfind(")") + 2).split(" ")
	if parts.size() < 13:
		return
	var used := (float(parts[11]) + float(parts[12])) / _ticks    # utime + stime
	var now := Time.get_ticks_msec() / 1000.0
	if _cpu_last >= 0.0 and now > _cpu_time:
		_cpu = (used - _cpu_last) / (now - _cpu_time) * 100.0
	_cpu_last = used
	_cpu_time = now


func _rss_mb() -> float:
	var f := FileAccess.open("/proc/self/status", FileAccess.READ)
	if f == null:
		return -1.0
	while not f.eof_reached():
		var line := f.get_line()
		if line.begins_with("VmRSS:"):
			return float(line.split(":")[1].strip_edges().split(" ")[0]) / 1024.0
	return -1.0
