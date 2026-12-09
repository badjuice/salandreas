class_name GunSound
extends RefCounted
## Procedural gun sounds (the repo has no audio files): a burst of filtered noise for the crack,
## a falling sine for the thump, and a tail; plus the dry-fire click, reload clacks and the
## pickup chime. Each one is made once and kept.

const RATE := 22050

static var _cache := {}


static func get_stream(id: String) -> AudioStreamWAV:
	if not _cache.has(id):
		_cache[id] = _make(id)
	return _cache[id]


## A one-off sound out in the world (an explosion, glass breaking): its own player, freed
## when done.
static func play_at(parent: Node, pos: Vector3, id: String, db := 0.0) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var a := AudioStreamPlayer3D.new()
	a.stream = get_stream(id)
	a.volume_db = db
	a.unit_size = 18.0
	a.max_distance = 300.0
	parent.add_child(a)
	a.global_position = pos
	Fx.placed(a)
	a.finished.connect(a.queue_free)
	a.play()


static func _make(id: String) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(id)
	var data := PackedFloat32Array()
	match id:
		"pistol":
			data = _shot(rng, 0.42, 0.035, 0.11, 115.0, 0.9)
		"smg":
			data = _shot(rng, 0.22, 0.022, 0.06, 140.0, 0.75)
		"assault_rifle":
			data = _shot(rng, 0.45, 0.03, 0.13, 95.0, 1.0)
		"lmg":
			data = _shot(rng, 0.5, 0.035, 0.15, 80.0, 1.0)
		"boca_bedj_pistol":
			# homemade: a dull heavy bang with a long rattling tail
			data = _shot(rng, 0.75, 0.05, 0.22, 85.0, 1.0)
		"boca_bedj_shotgun":
			data = _shot(rng, 1.1, 0.065, 0.34, 58.0, 1.0)
		"sniper":
			data = _shot(rng, 1.3, 0.05, 0.4, 60.0, 1.0)
		"explosion":
			data = _boom(rng, 2.2)
		"glass":
			data = _glass(rng, 0.6)
		"throw":
			data = _whoosh(rng, 0.3)
		"ignite":
			data = _boom(rng, 0.9, 0.35)
		"click":
			data = _clicks(rng, [0.0], 0.08)
		"reload":
			data = _clicks(rng, [0.0, 0.32, 0.62], 0.8)
		"hitmark":
			data = _chime([2400.0], 0.035)
		"killmark":
			data = _chime([1800.0, 2700.0], 0.045)
		"pickup":
			data = _chime([880.0, 1320.0, 1760.0], 0.09)
		"cash":
			data = _chime([1568.0, 2093.0], 0.07)
		_:
			data = _shot(rng, 0.3, 0.03, 0.1, 100.0, 0.8)
	var bytes := PackedByteArray()
	bytes.resize(data.size() * 2)
	for i in data.size():
		bytes.encode_s16(i * 2, int(clampf(data[i], -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = bytes
	return w


## crack: white noise, sharp attack, decaying with `crack`; thump: a sine falling from `freq`;
## tail: low-passed noise decaying with `tail` (the echo off the buildings).
static func _shot(rng: RandomNumberGenerator, length: float, crack: float, tail: float, freq: float, gain: float) -> PackedFloat32Array:
	var n := int(length * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	var lp2 := 0.0
	var ph := 0.0
	for i in n:
		var t := float(i) / RATE
		var noise := rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, noise, 0.35)
		lp2 = lerpf(lp2, noise, 0.06)
		var attack := minf(1.0, t / 0.0015)
		var f := freq * (0.55 + 0.45 * exp(-t / 0.05))
		ph += TAU * f / RATE
		var s := lp * exp(-t / crack) * 1.1
		s += sin(ph) * exp(-t / (crack * 1.6)) * 0.9
		s += lp2 * exp(-t / tail) * 2.2
		out[i] = tanh(s * attack * gain * 1.6) * 0.9
	return out


## A big low rumble: noise through a slow low-pass, a deep falling thump, long tail.
static func _boom(rng: RandomNumberGenerator, length: float, gain := 1.0) -> PackedFloat32Array:
	var n := int(length * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	var lp2 := 0.0
	var ph := 0.0
	for i in n:
		var t := float(i) / RATE
		var noise := rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, noise, 0.08)
		lp2 = lerpf(lp2, lp, 0.1)
		ph += TAU * (38.0 + 50.0 * exp(-t / 0.15)) / RATE
		var s := lp * exp(-t / 0.08) * 2.0 + lp2 * exp(-t / (length * 0.3)) * 5.0 + sin(ph) * exp(-t / 0.3) * 0.8
		out[i] = tanh(s * minf(1.0, t / 0.003) * gain * 1.8) * 0.95
	return out


## Glass breaking: bright noise bursts with ringing tinkles.
static func _glass(rng: RandomNumberGenerator, length: float) -> PackedFloat32Array:
	var n := int(length * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var hp := 0.0
	var prev := 0.0
	for i in n:
		var t := float(i) / RATE
		var noise := rng.randf_range(-1.0, 1.0)
		hp = noise - prev
		prev = noise
		out[i] = hp * exp(-t / 0.05) * 0.6
	for k in 14:
		var i0 := int(rng.randf_range(0.0, length * 0.6) * RATE)
		var f := rng.randf_range(2500.0, 6000.0)
		for j in int(0.12 * RATE):
			if i0 + j >= n:
				break
			var t := float(j) / RATE
			out[i0 + j] += sin(TAU * f * t) * exp(-t / 0.03) * 0.15
	return out


## A throw: a short band of noise rising and falling.
static func _whoosh(rng: RandomNumberGenerator, length: float) -> PackedFloat32Array:
	var n := int(length * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.15)
		out[i] = lp * sin(PI * t / length) * 0.5
	return out


static func _clicks(rng: RandomNumberGenerator, at: Array, length: float) -> PackedFloat32Array:
	var n := int(length * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for start in at:
		var i0 := int(float(start) * RATE)
		for k in int(0.03 * RATE):
			if i0 + k >= n:
				break
			var t := float(k) / RATE
			var s := rng.randf_range(-1.0, 1.0) * exp(-t / 0.004) * 0.7
			s += sin(TAU * 2400.0 * t) * exp(-t / 0.006) * 0.4
			out[i0 + k] += s
	return out


static func _chime(notes: Array, step: float) -> PackedFloat32Array:
	var n := int((step * notes.size() + 0.25) * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for j in notes.size():
		var i0 := int(step * j * RATE)
		for k in n - i0:
			var t := float(k) / RATE
			out[i0 + k] += sin(TAU * float(notes[j]) * t) * exp(-t / 0.12) * 0.28 * minf(1.0, t / 0.003)
	return out
