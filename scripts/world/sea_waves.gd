class_name SeaWaves
## The sea shader's travelling waves, in GDScript: what floats on the sea (a swimmer, the wake
## behind them) rides the same swell that is drawn. Both run on one clock: `time`, advanced by
## main.gd and handed to the shader as the global `sea_time`.

const MATERIAL := "res://assets/materials/sea.tres"
# (direction, wavelength, relative amplitude): keep in step with shaders/sea.gdshader
const WAVES := [Vector4(0.8, 0.6, 23.0, 1.0), Vector4(-0.3, 0.95, 14.0, 0.6),
	Vector4(0.95, -0.3, 9.0, 0.35), Vector4(-0.7, -0.7, 5.5, 0.2)]
const ROLLOVER := 3600.0      # the clock wraps (floats lose precision), like the shader's TIME

static var time := 0.0
static var _params := {}


## Advance the clock (once a frame) and hand it to the shader.
static func tick(delta: float) -> void:
	time = fmod(time + delta, ROLLOVER)
	RenderingServer.global_shader_parameter_set("sea_time", time)


static func _p(key: String, fallback: Variant) -> Variant:
	if _params.is_empty():
		_params.ok = true
		var m := load(MATERIAL) as ShaderMaterial
		if m:
			for k in ["sea_level", "wave_height", "wave_speed", "wave_fade_start", "wave_fade_end", "island_center", "wave_half"]:
				var v: Variant = m.get_shader_parameter(k)
				if v != null:
					_params[k] = v
	return _params.get(key, fallback)


## Height of the sea surface at world `xz`, over water `depth` metres deep (the waves calm down
## in the shallows, as in the shader).
static func height(xz: Vector2, depth := 10.0) -> float:
	return float(_p("sea_level", 0.0)) + offset(xz, depth)


## How far the waves lift (or drop) the surface at `xz` from the calm sea level.
static func offset(xz: Vector2, depth := 10.0) -> float:
	# the swell fades out at the edge of the water's fine grid (a rectangle round the core)
	var rel: Vector2 = (xz - _p("island_center", Vector2.ZERO)).abs() - _p("wave_half", Vector2(700, 700))
	var far := 1.0 - smoothstep(float(_p("wave_fade_start", -150.0)), float(_p("wave_fade_end", 48.0)),
		maxf(rel.x, rel.y))
	var amp: float = float(_p("wave_height", 0.22)) * far * (0.35 + 0.65 * smoothstep(0.0, 2.5, depth))
	var t: float = time * float(_p("wave_speed", 1.0))
	var h := 0.0
	for w: Vector4 in WAVES:
		var d := Vector2(w.x, w.y).normalized()
		var k := TAU / w.z
		var c := sqrt(9.81 / k)
		h += w.w * sin(k * (d.dot(xz) - c * t))
	return h / 2.15 * amp
