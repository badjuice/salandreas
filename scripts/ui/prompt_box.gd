class_name PromptBox
extends PanelContainer
## GTA-style help box: a dark translucent panel with the action the player can take where they
## stand ("Press F to teleport to the ZOO"), shown while Player.interactable offers one.

var player: Player
var _label: Label
var _text := ""


func setup(p: Player) -> void:
	player = p


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0.72)
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	add_theme_stylebox_override("panel", sb)
	_label = Label.new()
	_label.add_theme_font_size_override("font_size", 20)
	_label.add_theme_color_override("font_color", Color(0.95, 0.95, 0.95))
	add_child(_label)
	visible = false


## The text shown now ("" when hidden); tests read it.
func text() -> String:
	return _text if visible else ""


func _process(_delta: float) -> void:
	var t := ""
	if player and is_instance_valid(player.interactable) and player.state in [Player.State.GROUND, Player.State.AIR]:
		t = String(player.interactable.call("prompt"))
	if t != _text:
		_text = t
		_label.text = t
		reset_size()
	visible = t != ""
	if visible:
		var vs := get_viewport_rect().size
		position = Vector2((vs.x - size.x) * 0.5, vs.y * 0.68)
