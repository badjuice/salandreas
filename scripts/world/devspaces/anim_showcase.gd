class_name AnimShowcase
extends Node3D
## Zoo exhibit: plays one animation of the character in a loop. Animates only while the
## camera is near (culling: dozens of skinned characters would cost CPU for nothing).

@export var animation := "Idle"
@export var active_range := 45.0

var _ap: AnimationPlayer
var _check := 0.0


func _ready() -> void:
	_ap = find_child("AnimationPlayer", true, false)
	if _ap and _ap.has_animation(animation):
		# replay when done (the clips are shared with the player: don't change their loop mode)
		_ap.animation_finished.connect(func(_n: StringName) -> void: _ap.play(animation))
		_ap.play(animation)
	_check = randf() * 0.5


func _process(delta: float) -> void:
	_check -= delta
	if _check > 0.0 or _ap == null:
		return
	_check = 0.5
	var cam := get_viewport().get_camera_3d()
	var near := cam != null and cam.global_position.distance_to(global_position) < active_range
	_ap.active = near
