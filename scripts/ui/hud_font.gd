class_name HudFont
extends RefCounted
## The GTA HUD font. Pricedown (Typodermic, free incl. commercial use) when
## assets/fonts/pricedown.otf (or .ttf) is present, otherwise a heavy condensed system font.

const PATHS := ["res://assets/fonts/pricedown.otf", "res://assets/fonts/pricedown.ttf",
	"res://assets/fonts/pricedown bl.otf", "res://assets/fonts/pricedown bl.ttf"]

static var _font: Font


static func get_font() -> Font:
	if _font:
		return _font
	for p in PATHS:
		if ResourceLoader.exists(p):
			_font = load(p)
			return _font
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(["Pricedown", "Pricedown Bl", "Impact", "Anton", "Oswald",
		"DejaVu Sans Condensed", "Liberation Sans Narrow", "sans-serif"])
	sf.font_weight = 900
	sf.font_stretch = 75
	_font = sf
	return _font


static func is_pricedown() -> bool:
	return get_font() is FontFile


## A label in the HUD style: font, size, colour and a thick black outline.
static func label(size: int, color: Color, outline := 0) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", get_font())
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", outline if outline > 0 else maxi(4, size / 6))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l
