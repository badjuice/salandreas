class_name TeleportPad
extends Area3D
## Step on it to be sent to `target` (facing `target_yaw`). Pads link the gym, zoo, museum and
## town so the development spaces are quick to get around.

@export var target := Vector3.ZERO
@export var target_yaw := 0.0


func _ready() -> void:
	body_entered.connect(_on_body)


func _on_body(body: Node) -> void:
	if body is Player:
		(body as Player).teleport.call_deferred(target, target_yaw)
