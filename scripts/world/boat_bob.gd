class_name BoatBob
extends Node3D
## Gentle bobbing for a floating boat (heave, roll, pitch). Matches the sea shader's waves only
## loosely; it just has to look alive.

@export var phase := 0.0
@export var heave := 0.08
@export var roll := 0.035
@export var pitch := 0.02

var _base := Vector3.ZERO
var _yaw := 0.0


func _ready() -> void:
	_base = position
	_yaw = rotation.y


func _process(_delta: float) -> void:
	var t := Time.get_ticks_msec() * 0.001 + phase
	position.y = _base.y + sin(t * 1.3) * heave
	rotation = Vector3(sin(t * 0.9 + 1.0) * pitch, _yaw, sin(t * 1.1) * roll)
