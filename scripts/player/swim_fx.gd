class_name SwimFx
extends Node3D
## Water feedback for the swimmer: a foamy wake on the waves behind them while they swim on the
## surface, and a few breath bubbles rising from the mouth under water (a small exhale every
## couple of seconds, now and then a lone bubble; they pop at the surface).

const WAKE_LIFE := 2.0         # s a stretch of wake lasts
const WAKE_STEP := 0.1         # s between trail points
const MAX_BUBBLES := 24

var player: Player
var _trail: Array = []         # {p: Vector2 (xz), t: float (birth), s: float (strength)}
var _step := 0.0
var _clock := 0.0
var _wake: MeshInstance3D
var _mesh := ImmediateMesh.new()
var _bubbles: Array = []       # {p: Vector3, v: float (up), r: float, ph: float}
var _bub_mm: MultiMesh
var _next_breath := 1.2
var _burst_left := 0
var _burst_gap := 0.0
var _head := -1


func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY
	_wake = MeshInstance3D.new()
	_wake.mesh = _mesh
	_wake.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var wm := ShaderMaterial.new()
	wm.shader = load("res://shaders/wake.gdshader")
	wm.render_priority = 1              # over the (transparent) sea
	_wake.material_override = wm
	add_child(_wake)
	_bub_mm = MultiMesh.new()
	_bub_mm.transform_format = MultiMesh.TRANSFORM_3D
	var q := QuadMesh.new()
	var bm := ShaderMaterial.new()
	bm.shader = load("res://shaders/bubble.gdshader")
	bm.render_priority = 2
	q.material = bm
	_bub_mm.mesh = q
	_bub_mm.instance_count = MAX_BUBBLES
	_bub_mm.visible_instance_count = 0
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = _bub_mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.extra_cull_margin = 16.0
	add_child(mmi)


func _process(delta: float) -> void:
	if player == null:
		return
	_clock += delta
	_update_wake(delta)
	_update_bubbles(delta)


# ------------------------------------------------------------------------ wake --

func _update_wake(delta: float) -> void:
	var pos := player.global_position
	var xz := Vector2(pos.x, pos.z)
	var hs := Vector2(player.velocity.x, player.velocity.z).length()
	var swimming := player.state == Player.State.SWIM and hs > 0.5
	_step -= delta
	if swimming and _step <= 0.0:
		_step = WAKE_STEP
		_trail.append({"p": xz, "t": _clock, "s": clampf(hs / player.swim_sprint_speed, 0.35, 1.0)})
	while not _trail.is_empty() and _clock - float(_trail[0].t) > WAKE_LIFE:
		_trail.pop_front()
	_mesh.clear_surfaces()
	var pts := _trail.duplicate()
	if swimming:
		# the newest end sits at the swimmer's chest
		var fwd := Vector2(player.velocity.x, player.velocity.z).normalized()
		pts.append({"p": xz + fwd * 0.3, "t": _clock, "s": pts.back().s if not pts.is_empty() else 0.5})
	if pts.size() < 2:
		return
	_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in pts.size():
		var a: Dictionary = pts[i]
		var age := clampf((_clock - float(a.t)) / WAKE_LIFE, 0.0, 1.0)
		var prev: Vector2 = pts[maxi(i - 1, 0)].p
		var next: Vector2 = pts[mini(i + 1, pts.size() - 1)].p
		var dir := next - prev
		if dir.length() < 0.001:
			dir = Vector2.UP
		var side := Vector2(-dir.y, dir.x).normalized()
		# the V opens behind the swimmer: narrow at the shoulders, wider as it spreads
		var half := 0.3 + age * WAKE_LIFE * 0.45
		for k: float in [0.0, 1.0]:
			var e: Vector2 = a.p + side * half * (k * 2.0 - 1.0)
			var y := SeaWaves.height(e) + 0.025
			_mesh.surface_set_color(Color(1, 1, 1, a.s))
			_mesh.surface_set_uv(Vector2(k, age))
			_mesh.surface_add_vertex(Vector3(e.x, y, e.y))
	_mesh.surface_end()


# --------------------------------------------------------------------- bubbles --

func _head_pos() -> Vector3:
	var sk := player.find_child("Skeleton3D", true, false) as Skeleton3D
	if sk and _head < 0:
		for b in ["DEF-head", "DEF-spine.006", "DEF-spine.005"]:
			_head = sk.find_bone(b)
			if _head >= 0:
				break
	if sk and _head >= 0:
		var t := sk.global_transform * sk.get_bone_global_pose(_head)
		# the mouth: a little up the head and to the front
		return t.origin + t.basis.y.normalized() * 0.08 - player.model.global_basis.z * 0.1
	return player.global_position + Vector3.UP * 1.6


func _update_bubbles(delta: float) -> void:
	var under := player.state == Player.State.DIVE or (player.head_underwater and player.state != Player.State.DEAD)
	if under:
		_next_breath -= delta
		if _next_breath <= 0.0:
			# breathe out: a short string of bubbles; sometimes just one
			_burst_left = randi_range(3, 6) if randf() < 0.8 else 1
			_next_breath = randf_range(1.8, 3.2)
		if _burst_left > 0:
			_burst_gap -= delta
			if _burst_gap <= 0.0:
				_burst_gap = randf_range(0.04, 0.1)
				_burst_left -= 1
				if _bubbles.size() < MAX_BUBBLES:
					var h := _head_pos()
					_bubbles.append({"p": h + Vector3(randf_range(-0.03, 0.03), 0, randf_range(-0.03, 0.03)),
						"v": randf_range(0.2, 0.4), "r": randf_range(0.012, 0.035), "ph": randf() * TAU,
						"top": randf_range(0.8, 1.3)})
	else:
		_next_breath = minf(_next_breath, 0.6)
		_burst_left = 0
	var i := 0
	while i < _bubbles.size():
		var b: Dictionary = _bubbles[i]
		# bigger bubbles rise faster; they wobble a little on the way
		b.v = move_toward(b.v, float(b.top) * (0.7 + b.r * 9.0), delta * 1.5)
		b.ph += delta * 9.0
		var p: Vector3 = b.p
		p += Vector3(cos(b.ph) * 0.06, b.v, sin(b.ph * 0.8) * 0.06) * delta
		b.p = p
		if p.y > SeaWaves.height(Vector2(p.x, p.z)) - 0.02:
			_bubbles.remove_at(i)
			continue
		i += 1
	for k in _bubbles.size():
		var b: Dictionary = _bubbles[k]
		var r: float = b.r * 2.0 * (1.0 + 0.12 * sin(b.ph * 1.7))
		_bub_mm.set_instance_transform(k, Transform3D(Basis.from_scale(Vector3.ONE * r), b.p))
	_bub_mm.visible_instance_count = _bubbles.size()
