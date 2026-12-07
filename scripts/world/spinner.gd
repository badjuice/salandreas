class_name Spinner
extends Node3D
## Turns slowly around its local Y axis (a radar dish on its turntable). Stops far from the
## camera, where nobody would see it turn.

@export var speed := 0.6          # rad/s
@export var range_end := 700.0


func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam and cam.global_position.distance_squared_to(global_position) > range_end * range_end:
		return
	rotate_y(speed * delta)
