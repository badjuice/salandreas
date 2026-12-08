class_name HudFont
extends RefCounted
## The GTA HUD font. Pricedown (Typodermic) when a copy sits in assets/fonts/, otherwise a
## heavy condensed system font. The font file is never committed: Typodermic's free desktop
## licence forbids sharing it or embedding it in a game (see CREDITS.md).

## In order: Pricedown, then Pixeldown (Vasily Draigo, a pixel take on it), then a system font.
## Neither font file is in the repository (their licences don't allow it): drop your own copies in.
const PATHS := ["res://assets/fonts/Pricedown Bl.otf", "res://assets/fonts/pricedown.otf",
	"res://assets/fonts/pricedown.ttf", "res://assets/fonts/pricedown bl.otf",
	"res://assets/fonts/pixeldown.ttf", "res://assets/fonts/Pixeldown.ttf"]

static var _font: Font
## Other faces, by use, each falling back to the HUD font when its file isn't there (none are
## in the repository: drop your own copies in assets/fonts/):
##   vehicle:  Bank Gothic, the vehicle name in the corner
##   location: Chapter Twelve, the area name in the corner
const FACES := {
	"vehicle": ["res://assets/fonts/BankGothic.otf", "res://assets/fonts/bankgothic.ttf", "res://assets/fonts/BankGothic.ttf"],
	"location": ["res://assets/fonts/ChapterTwelve.otf", "res://assets/fonts/ChapterTwelve.ttf"],
}
static var _faces := {}


## The font for a use in FACES (or the HUD font).
static func face(use: String) -> Font:
	if _faces.has(use):
		return _faces[use]
	var f: Font = null
	for p: String in FACES.get(use, []):
		if ResourceLoader.exists(p):
			f = load(p)
			break
	if f == null:
		f = get_font()
	_faces[use] = f
	return f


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
static func label(size: int, color: Color, outline := 0, use := "") -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", face(use) if use != "" else get_font())
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", outline if outline > 0 else maxi(4, size / 6))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l
