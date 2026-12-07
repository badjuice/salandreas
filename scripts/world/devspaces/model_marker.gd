class_name ModelMarker
extends Node3D
## "You are here" pin on the museum's scale model: follows the player, scaled down.

@export var map_mid := Vector2.ZERO     # world XZ at the model's centre
@export var model_scale := 1.0 / 60.0
@export var top := 0.0                  # model height of the sea bed (lowest point)
@export var low := -8.0                 # world height shown at `top`
@export var vex := 2.0

var _player: Node3D


func _process(_delta: float) -> void:
	if _player == null:
		_player = get_tree().root.find_child("Player", true, false) as Node3D
		if _player == null:
			return
	var p := _player.global_position
	var parent_pos := (get_parent() as Node3D).global_position
	global_position = Vector3(parent_pos.x + (p.x - map_mid.x) * model_scale,
		top + (maxf(p.y, low) - low) * model_scale * vex,
		parent_pos.z + (p.z - map_mid.y) * model_scale)
	rotation.y += _delta * 2.0
