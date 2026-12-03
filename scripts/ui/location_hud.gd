class_name LocationHud
extends VBoxContainer
## GTA-style location text in the bottom-right corner: street name (small) above the district
## name (big). Shown when either changes, then fades out.

const SHOW_TIME := 4.0
const FADE_TIME := 1.0

@export var player_path: NodePath
@export var info_path: NodePath

var player: Node3D
var info: LocationInfo
var _street := ""
var _zone := ""
var _timer := 0.0
var _poll := 0.0
var _street_label := Label.new()
var _zone_label := Label.new()


func _ready() -> void:
	player = get_node_or_null(player_path)
	info = get_node_or_null(info_path)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	alignment = BoxContainer.ALIGNMENT_END
	for l in [_street_label, _zone_label]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
		add_child(l)
	_street_label.add_theme_font_size_override("font_size", 20)
	_street_label.add_theme_constant_override("outline_size", 5)
	_street_label.add_theme_color_override("font_color", Color(1.0, 0.95, 0.8))
	_zone_label.add_theme_font_size_override("font_size", 34)
	_zone_label.add_theme_constant_override("outline_size", 8)
	_zone_label.add_theme_color_override("font_color", Color(1, 1, 1))
	modulate.a = 0.0


func _process(delta: float) -> void:
	if player == null or info == null:
		return
	_poll -= delta
	if _poll <= 0.0:
		_poll = 0.3
		var p := Vector2(player.global_position.x, player.global_position.z)
		var street := info.street_at(p)
		var zone := info.zone_at(p)
		if zone != _zone or (street != _street and street != ""):
			_street_label.text = street
			_zone_label.text = zone
			_timer = SHOW_TIME
		_street = street
		_zone = zone
	_timer -= delta
	modulate.a = clampf((_timer + FADE_TIME) / FADE_TIME, 0.0, 1.0) if _timer < 0.0 else 1.0
