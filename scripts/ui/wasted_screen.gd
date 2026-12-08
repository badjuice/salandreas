class_name WastedScreen
extends Control
## GTA death screen: the picture drains to grey and slows down, "WASTED" in red Pricedown
## on a dark band, then a fade to black, a respawn at the hospital and a fade back in.

signal finished

const GREY_TIME := 1.2
const HOLD := 4.0
const FADE := 0.7

var _grey: ColorRect
var _band: ColorRect
var _title: Label
var _black: ColorRect
var _t := -1.0
var _respawned := false
var _respawn: Callable
var word := "wasted"           # or "busted" (the same screen, GTA style)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_grey = ColorRect.new()
	_grey.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_grey.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
uniform sampler2D screen: hint_screen_texture, filter_linear;
uniform float amount = 0.0;
void fragment() {
	vec3 c = texture(screen, SCREEN_UV).rgb;
	float g = dot(c, vec3(0.299, 0.587, 0.114));
	vec3 grey = vec3(g) * vec3(1.0, 0.97, 0.94);
	vec2 d = SCREEN_UV - 0.5;
	float vignette = 1.0 - dot(d, d) * 1.2 * amount;
	COLOR = vec4(mix(c, grey, amount) * vignette, 1.0);
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	_grey.material = mat
	add_child(_grey)
	_band = ColorRect.new()
	_band.color = Color(0, 0, 0, 0.55)
	_band.set_anchors_and_offsets_preset(Control.PRESET_HCENTER_WIDE)
	_band.offset_top = -70
	_band.offset_bottom = 70
	_band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_band)
	_title = HudFont.label(110, Color(0.78, 0.10, 0.09), 10)
	_title.text = "wasted" if HudFont.is_pricedown() else "WASTED"
	_title.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(_title)
	_black = ColorRect.new()
	_black.color = Color(0, 0, 0, 0)
	_black.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_black)
	visible = false


## Start the sequence; respawn is called while the screen is black.
func play(respawn: Callable, word := "wasted") -> void:
	self.word = word
	_title.text = word if HudFont.is_pricedown() else word.to_upper()
	_respawn = respawn
	_respawned = false
	_t = 0.0
	visible = true


## True once the screen is past black and has respawned the player (fading back in).
func is_respawning() -> bool:
	return _respawned


## Stand down without respawning (the player came back some other way: a cheat, a test).
func cancel() -> void:
	if _t < 0.0:
		return
	_t = -1.0
	_respawned = true
	Engine.time_scale = 1.0
	visible = false
	_grey.visible = true
	_band.visible = true
	_title.visible = true
	_black.color.a = 0.0
	(_grey.material as ShaderMaterial).set_shader_parameter("amount", 0.0)


func _process(delta: float) -> void:
	if _t < 0.0:
		return
	# real time, so the slow-motion doesn't slow the screen down
	_t += delta / maxf(0.05, Engine.time_scale)
	var g := clampf(_t / GREY_TIME, 0.0, 1.0)
	(_grey.material as ShaderMaterial).set_shader_parameter("amount", g)
	Engine.time_scale = lerpf(1.0, 0.35, g) if not _respawned else 1.0
	var show_title := clampf((_t - GREY_TIME * 0.6) / 0.4, 0.0, 1.0)
	_band.modulate.a = show_title
	_title.modulate.a = show_title
	var out_start := GREY_TIME + HOLD
	if _t < out_start:
		_black.color.a = 0.0
	elif _t < out_start + FADE:
		_black.color.a = (_t - out_start) / FADE
	else:
		if not _respawned:
			_respawned = true
			Engine.time_scale = 1.0
			_grey.visible = false
			_band.visible = false
			_title.visible = false
			if _respawn.is_valid():
				_respawn.call()
		_black.color.a = 1.0 - clampf((_t - out_start - FADE - 0.3) / FADE, 0.0, 1.0)
		if _black.color.a <= 0.0:
			_t = -1.0
			visible = false
			_grey.visible = true
			_band.visible = true
			_title.visible = true
			finished.emit()
