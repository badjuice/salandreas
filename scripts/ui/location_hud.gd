class_name LocationHud
extends VBoxContainer
## GTA-style text in the bottom-right corner: the vehicle name when getting in (GTA SA/V, in
## Bank Gothic) and the area name (big, in Chapter Twelve). Each line shows only when its own
## value changes (to something new, held for a moment: no flicker at borders), then fades out.
## No street names.

const SHOW_TIME := 4.0
const FADE_TIME := 1.0
const SETTLE := 1.0           # a new street / zone must hold this long before it shows

@export var player_path: NodePath
@export var info_path: NodePath

var player: Node3D
var info: LocationInfo
var _zone := ""              # last shown
var _cand_zone := ""         # waiting to settle
var _zone_hold := 0.0
var _zone_timer := 0.0
var _poll := 0.0
var _zone_label: Label
var _vehicle_label: Label
var _vehicle_timer := 0.0
var _last_pos := Vector2.INF  # a jump (teleport, respawn) shows the new place at once


func _ready() -> void:
	player = get_node_or_null(player_path)
	info = get_node_or_null(info_path)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	alignment = BoxContainer.ALIGNMENT_END
	_vehicle_label = HudFont.label(34, Color(0.36, 0.72, 0.30), 7, "vehicle")
	_zone_label = HudFont.label(60, Color(0.70, 0.42, 0.92), 9, "location")   # purple
	for l in [_vehicle_label, _zone_label]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		add_child(l)
	_vehicle_label.modulate.a = 0.0
	_zone_label.modulate.a = 0.0


## GTA: the vehicle's name in the corner when you get in.
func show_vehicle(title: String) -> void:
	_vehicle_label.text = title
	_vehicle_timer = SHOW_TIME


func _process(delta: float) -> void:
	if player == null or info == null:
		return
	_poll -= delta
	if _poll <= 0.0:
		var dt := 0.3 - _poll
		_poll = 0.3
		var p := Vector2(player.global_position.x, player.global_position.z)
		var zone := info.zone_at(p)
		var jumped := _last_pos != Vector2.INF and p.distance_to(_last_pos) > 40.0
		_last_pos = p
		if jumped:
			_zone_hold = SETTLE
			_cand_zone = zone
		if zone != "" and zone != _zone:
			_zone_hold = _zone_hold + dt if zone == _cand_zone else 0.0
			_cand_zone = zone
			if _zone_hold >= SETTLE or _zone == "":
				_zone = zone
				_zone_label.text = zone
				# the Chapter Twelve demo draws a licence notice for every digit (África 70)
				var digits := RegEx.create_from_string("[0-9]").search(zone) != null
				_zone_label.add_theme_font_override("font", HudFont.get_font() if digits else HudFont.face("location"))
				_zone_timer = SHOW_TIME
		else:
			_zone_hold = 0.0
	_zone_timer -= delta
	_vehicle_timer -= delta
	_zone_label.modulate.a = _fade(_zone_timer)
	_vehicle_label.modulate.a = _fade(_vehicle_timer)


func _fade(t: float) -> float:
	return clampf((t + FADE_TIME) / FADE_TIME, 0.0, 1.0) if t < 0.0 else 1.0
