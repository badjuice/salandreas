class_name HelpPanel
extends Label
## Controls on the left, one per line. Shows the driving controls while in a vehicle.
## F1 hides it (and the stats).

const ON_FOOT := [
	["WASD", "move"],
	["Shift", "sprint"],
	["Alt", "walk"],
	["Space", "jump / vault / climb"],
	["C", "crouch (running: slide)"],
	["Q", "roll"],
	["F", "enter vehicle (either side; steal it from a driver)"],
	["F", "on a pad: teleport; at a weapon: swap; overturned car: flip"],
	["LMB", "light punch (fists, also on the run)"],
	["RMB", "fighting stance"],
	["  LMB", "punch (x3: combo)"],
	["  F", "kick"],
	["  Space", "dodge"],
	["RMB", "aim (gun or throwable)"],
	["  LMB", "shoot (alone: from the hip)"],
	["  LMB", "throwable: hold, let go to throw"],
	["  R", "reload"],
	["  Shift", "other shoulder"],
	["  Wheel", "sniper: zoom"],
	["Wheel", "next / previous weapon"],
	["MMB", "weapon wheel (hold)"],
	["Mouse", "look"],
	["Ledge", "A/D shimmy, W up, S drop"],
	["Water", "C dive, Space up"],
	["M", "map"],
	["Tab", "dev menu"],
	["Esc", "free mouse"],
	["F1", "hide help"],
]
const DRIVING := [
	["W", "accelerate"],
	["S", "brake / reverse"],
	["A / D", "steer"],
	["Space", "handbrake"],
	["H", "horn"],
	["F", "exit (fast: jump out)"],
	["Mouse", "look around"],
	["M", "map"],
	["F1", "hide help"],
]

var player: Player
var _driving := -1


func setup(p: Player) -> void:
	player = p


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	position = Vector2(16, 12)
	add_theme_font_size_override("font_size", 14)
	add_theme_color_override("font_color", Color(1, 1, 1, 0.9))
	add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	add_theme_constant_override("outline_size", 4)
	_refresh(false)


func _process(_delta: float) -> void:
	if player:
		_refresh(player.state in [Player.State.DRIVE, Player.State.ENTER_VEHICLE, Player.State.EXIT_VEHICLE])


func _refresh(driving: bool) -> void:
	if int(driving) == _driving:
		return
	_driving = int(driving)
	var lines := PackedStringArray()
	for row in (DRIVING if driving else ON_FOOT):
		lines.append("%-6s %s" % row)
	text = "\n".join(lines)
