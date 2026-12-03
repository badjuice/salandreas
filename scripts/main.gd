extends Node3D
## Game entry point: puts the player on the spawn marker baked into the world and runs the HUD.

@onready var world: Node3D = $World
@onready var player: Player = $Player
@onready var help: Label = $HUD/Help
@onready var debug_label: Label = $HUD/Debug


func _ready() -> void:
	var spawn := world.get_node_or_null("PlayerSpawn") as Marker3D
	if spawn:
		player.teleport(spawn.global_position + Vector3.UP * 0.2, spawn.global_rotation.y)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_help"):
		help.visible = not help.visible
		debug_label.visible = help.visible


func _process(_delta: float) -> void:
	if debug_label.visible:
		var p := player.global_position
		debug_label.text = "v%s   %d fps   pos %.0f, %.1f, %.0f   speed %.1f m/s" % [
			ProjectSettings.get_setting("application/config/version", "?"), Engine.get_frames_per_second(), p.x, p.y, p.z, player.horizontal_speed()]
