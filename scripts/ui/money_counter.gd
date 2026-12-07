class_name MoneyCounter
extends Control
## GTA money in Cape Verdean escudos (00017438$00), drawn as an odometer: every digit is a reel
## that scrolls to the next number, and a reel only turns over when the one to its right passes
## 9 -> 0, like a slot machine / car odometer. The zeros in front of the amount are dimmed.

const DIGITS := 8
const DIM := 0.32
## The "$00" after the amount is set smaller, sitting on the same baseline.
const CENTS_SCALE := 0.66

@export var font_size := 31
@export var color := Color(0.30, 0.62, 0.24)
@export var outline := 6

## The value on the reels (fractional while rolling) and the value it rolls to.
var shown := 0.0
var target := 0

var _font: Font
var _cell := 0.0
var _sign_w := 0.0
var _small := 0
var _small_cell := 0.0
var _h := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	_font = HudFont.get_font()
	for d in 10:
		_cell = maxf(_cell, _font.get_string_size(str(d), HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x)
	_cell += 1.0
	_small = roundi(font_size * CENTS_SCALE)
	for d in 10:
		_small_cell = maxf(_small_cell, _font.get_string_size(str(d), HORIZONTAL_ALIGNMENT_LEFT, -1, _small).x)
	_small_cell += 1.0
	_sign_w = _font.get_string_size("$", HORIZONTAL_ALIGNMENT_LEFT, -1, _small).x + 2.0
	_h = _font.get_height(font_size)


func set_now(v: int) -> void:
	target = v
	shown = v


func _process(delta: float) -> void:
	var t := float(target)
	if not is_equal_approx(shown, t):
		# fast for big changes, at least a few digits a second for small ones (GTA counts up)
		var step := maxf(absf(t - shown) * 4.0, 60.0) * delta
		shown = move_toward(shown, t, step)
	queue_redraw()


## Reel position of digit i (0 = units) for the value v: whole part = digit shown, fraction =
## how far it has rolled towards the next one (only while all lower digits pass 9 -> 0).
static func reel(v: float, i: int) -> float:
	var p := pow(10.0, i)
	var d := fmod(floorf(v / p), 10.0)
	if i == 0:
		return d + (v - floorf(v))
	var lower := fmod(v, p)            # what the lower reels show, 0..p
	var roll := clampf((lower - (p - 1.0)) / 1.0, 0.0, 1.0)
	return d + roll


func _draw() -> void:
	if _font == null:
		return
	var total := _cell * DIGITS + _sign_w + _small_cell * 2.0 + 1.0
	var x := size.x - total
	var base := (size.y - _h) * 0.5 + _font.get_ascent(font_size)
	var lead := DIGITS - str(maxi(target, int(shown))).length()      # leading zeros: dimmed
	for k in DIGITS:
		var i := DIGITS - 1 - k
		var r := reel(maxf(shown, 0.0), i)
		var a := DIM if k < lead and r < 0.05 else 1.0
		_reel(x, base, r, a)
		x += _cell
	x += 1.0
	_glyph("$", x, base, 1.0, _small, _sign_w)
	x += _sign_w
	_glyph("0", x, base, 1.0, _small, _small_cell)
	_glyph("0", x + _small_cell, base, 1.0, _small, _small_cell)


func _reel(x: float, base: float, r: float, alpha: float) -> void:
	var d := int(floorf(r)) % 10
	var f := r - floorf(r)
	var lh := _h * 0.92
	_glyph(str(d), x, base - f * lh, alpha)
	if f > 0.001:
		_glyph(str((d + 1) % 10), x, base + (1.0 - f) * lh, alpha)


func _glyph(s: String, x: float, y: float, alpha: float, fs := -1, cell := -1.0) -> void:
	if fs < 0:
		fs = font_size
	if cell < 0.0:
		cell = _cell
	var w := _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var p := Vector2(x + (cell - w) * 0.5, y)
	var ol := outline if fs == font_size else maxi(3, roundi(outline * CENTS_SCALE))
	if ol > 0:
		draw_string_outline(_font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, ol, Color(0, 0, 0, alpha))
	draw_string(_font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(color, alpha))
