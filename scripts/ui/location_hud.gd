class_name LocationHud
extends VBoxContainer
## GTA-style text in the bottom-right corner, in Pricedown: the vehicle name when getting in
## (GTA SA/V), the street name (small) and the neighbourhood (big). Each line shows only when
## its own value changes (to something new, held for a moment: no flicker at junctions and
## borders, nothing when stepping off a street and back), then fades out.

const SHOW_TIME := 4.0
const FADE_TIME := 1.0
const SETTLE := 1.0           # a new street / zone must hold this long before it shows

@export var player_path: NodePath
@export var info_path: NodePath

var player: Node3D
var info: LocationInfo
var _street := ""            # last shown
var _zone := ""
var _cand_street := ""       # candidates waiting to settle
var _cand_zone := ""
var _street_hold := 0.0
var _zone_hold := 0.0
var _street_timer := 0.0
var _zone_timer := 0.0
var _poll := 0.0
var _street_label: Label
var _zone_label: Label
var _vehicle_label: Label
var _vehicle_timer := 0.0
var _last_pos := Vector2.INF  # a jump (teleport, respawn) shows the new place at once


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
		var dt := 0.3 - _poll
		_poll = 0.3
		var p := Vector2(player.global_position.x, player.global_position.z)
		var street := info.street_at(p)
		var zone := info.zone_at(p)
		var jumped := _last_pos != Vector2.INF and p.distance_to(_last_pos) > 40.0
		_last_pos = p
		if jumped:
			_street_hold = SETTLE
			_zone_hold = SETTLE
			_cand_street = street
			_cand_zone = zone
			if street == "":
				_street_timer = 0.0
		# street: blanks (between roads, off-road) never count as a change
		if street != "" and street != _street:
			_street_hold = _street_hold + dt if street == _cand_street else 0.0
			_cand_street = street
			if _street_hold >= SETTLE or _street == "":
				_street = street
				_street_label.text = street
				_street_timer = SHOW_TIME
		else:
			_street_hold = 0.0
		if zone != "" and zone != _zone:
			_zone_hold = _zone_hold + dt if zone == _cand_zone else 0.0
			_cand_zone = zone
			if _zone_hold >= SETTLE or _zone == "":
				_zone = zone
				_zone_label.text = zone
				_zone_timer = SHOW_TIME
		else:
			_zone_hold = 0.0
	_street_timer -= delta
	_zone_timer -= delta
	_vehicle_timer -= delta
	_street_label.modulate.a = _fade(_street_timer)
	_zone_label.modulate.a = _fade(_zone_timer)
	_vehicle_label.modulate.a = _fade(_vehicle_timer)


func _fade(t: float) -> float:
	return clampf((t + FADE_TIME) / FADE_TIME, 0.0, 1.0) if t < 0.0 else 1.0
