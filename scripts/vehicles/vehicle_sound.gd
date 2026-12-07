class_name VehicleSound
extends AudioStreamPlayer3D
## Procedural engine and horn (the repo has no audio files): a few detuned saw and pulse
## harmonics at a pitch from the engine revs, rougher under load, plus a two-tone horn.
## Only plays while someone drives the vehicle.

const MIX := 22050.0

var running := false
var rpm := 0.0
var load := 0.0
var horn := false

var _gen: AudioStreamGeneratorPlayback
var _phase := 0.0
var _phase2 := 0.0
var _horn_a := 0.0
var _horn_b := 0.0
var _level := 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	var g := AudioStreamGenerator.new()
	g.mix_rate = MIX
	g.buffer_length = 0.12
	stream = g
	unit_size = 8.0
	max_distance = 80.0
	volume_db = -4.0


func _process(_delta: float) -> void:
	if not running and not horn and _level < 0.001:
		if playing:
			stop()
		return
	if not playing:
		play()
		_gen = get_stream_playback() as AudioStreamGeneratorPlayback
	if _gen == null:
		return
	var frames := _gen.get_frames_available()
	var freq := 28.0 + rpm * 115.0
	var target := (0.22 + 0.18 * load) if running else 0.0
	for i in frames:
		_level = lerpf(_level, target, 0.0008)
		_phase = fmod(_phase + freq / MIX, 1.0)
		_phase2 = fmod(_phase2 + freq * 0.503 / MIX, 1.0)
		var saw := _phase * 2.0 - 1.0
		var pulse := 1.0 if _phase2 < 0.3 else -0.4
		var s := (saw * 0.55 + pulse * 0.35 + _rng.randf_range(-1.0, 1.0) * (0.08 + 0.12 * load)) * _level
		if horn:
			_horn_a = fmod(_horn_a + 415.0 / MIX, 1.0)
			_horn_b = fmod(_horn_b + 520.0 / MIX, 1.0)
			s += ((1.0 if _horn_a < 0.5 else -1.0) + (1.0 if _horn_b < 0.5 else -1.0)) * 0.12
		_gen.push_frame(Vector2(s, s))
