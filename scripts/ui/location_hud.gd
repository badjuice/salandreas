class_name LocationHud
extends VBoxContainer
## GTA-style text in the bottom-right corner, in Pricedown: the vehicle name when getting in
## (GTA SA/V), the street name (small) and the neighbourhood (big). Each shows when it
## changes, then fades out.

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
var _street_label: Label
var _zone_label: Label
var _vehicle_label: Label
var _vehicle_timer := 0.0


func _ready() -> void:
	player = get_node_or_null(player_path)
	info = get_node_or_null(info_path)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	alignment = BoxContainer.ALIGNMENT_END
	_vehicle_label = HudFont.label(40, Color(0.36, 0.72, 0.30), 8)
	_street_label = HudFont.label(26, Color(1.0, 0.95, 0.8), 6)
	_zone_label = HudFont.label(52, Color(1.0, 0.97, 0.88), 10)
	for l in [_vehicle_label, _street_label, _zone_label]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		add_child(l)
	_vehicle_label.modulate.a = 0.0
	_street_label.modulate.a = 0.0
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
	_vehicle_timer -= delta
	var a := _fade(_timer)
	_street_label.modulate.a = a
	_zone_label.modulate.a = a
	_vehicle_label.modulate.a = _fade(_vehicle_timer)


func _fade(t: float) -> float:
	return clampf((t + FADE_TIME) / FADE_TIME, 0.0, 1.0) if t < 0.0 else 1.0
