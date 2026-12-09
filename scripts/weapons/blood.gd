class_name Blood
extends RefCounted
## Blood (GTA): a spray of droplets where someone is shot or run over, splats on the ground
## around it, and a pool that slowly spreads under the dead. The splats are decals on the
## ground (a procedural blotch), kept to the newest MAX_DECALS and fading out after a minute.

const MAX_DECALS := 80
const LIFE := 60.0
const RED := Color(0.42, 0.02, 0.02)

static var _decals: Array = []
static var _tex: Array = []
static var _rng := RandomNumberGenerator.new()


## Droplets flying along dir (spread out), falling to the ground.
static func spray(parent: Node, pos: Vector3, dir: Vector3, n := 14, speed := 2.5) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var p := CPUParticles3D.new()
	p.layers = 2              # not render layer 1: decals skip it
	p.one_shot = true
	p.emitting = true
	p.amount = n
	p.lifetime = 0.8
	p.explosiveness = 0.95
	p.direction = dir.normalized() if dir.length() > 0.01 else Vector3.UP
	p.spread = 30.0
	p.initial_velocity_min = speed * 0.4
	p.initial_velocity_max = speed
	p.gravity = Vector3(0, -9.8, 0)
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.4
	var q := QuadMesh.new()
	q.size = Vector2(0.065, 0.065)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.albedo_texture = Explosion._puff_texture()
	m.albedo_color = Color(0.5, 0.02, 0.02)
	q.material = m
	p.mesh = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(p)
	p.global_position = pos
	Fx.placed(p)
	parent.get_tree().create_timer(1.5).timeout.connect(p.queue_free)


## A splat on the ground below pos (nothing if there's no ground within 3 m).
static func splat(parent: Node, pos: Vector3, size := 0.7, fades := true) -> Decal:
	if parent == null or not parent.is_inside_tree():
		return null
	var space := (parent as Node3D).get_world_3d().direct_space_state if parent is Node3D else null
	if space == null:
		return null
	var r := space.intersect_ray(PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 0.4, pos + Vector3.DOWN * 3.0, 1))
	if r.is_empty():
		return null
	var d := Decal.new()
	d.texture_albedo = _texture()
	d.modulate = Color(1, 1, 1, 0.92)
	d.size = Vector3(size, 0.5, size)
	d.upper_fade = 0.2
	d.lower_fade = 0.2
	d.cull_mask = 1
	parent.add_child(d)
	var n: Vector3 = r.normal
	var up := n if n.length() > 0.5 else Vector3.UP
	var side := up.cross(Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT).normalized()
	d.global_transform = Transform3D(Basis(side, up, side.cross(up)).rotated(up, _rng.randf() * TAU), r.position)
	_keep(d, fades)
	return d


## A pool spreading under a body over a few seconds.
## Grows once and stays (the body owns it and removes it with itself).
static func pool(parent: Node, pos: Vector3) -> Decal:
	var d := splat(parent, pos, 0.3, false)
	if d == null:
		return null
	var tw := d.create_tween()
	tw.tween_property(d, "size", Vector3(1.7, 0.5, 1.7), 6.0).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	return d


## A red mist puff right on the wound: a few soft blobs that swell and fade.
static func mist(parent: Node, pos: Vector3, size := 0.22) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var p := CPUParticles3D.new()
	p.layers = 2
	p.one_shot = true
	p.emitting = true
	p.amount = 6
	p.lifetime = 0.45
	p.explosiveness = 1.0
	p.direction = Vector3.UP
	p.spread = 180.0
	p.initial_velocity_min = 0.2
	p.initial_velocity_max = 0.7
	p.gravity = Vector3(0, -1.5, 0)
	p.scale_amount_min = 0.7
	p.scale_amount_max = 1.3
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.5))
	curve.add_point(Vector2(1, 1.4))
	p.scale_amount_curve = curve
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.6, 0.03, 0.03, 0.85))
	ramp.set_color(1, Color(0.35, 0.02, 0.02, 0.0))
	p.color_ramp = ramp
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = Explosion._puff_texture()
	q.material = m
	p.mesh = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(p)
	p.global_position = pos
	Fx.placed(p)
	parent.get_tree().create_timer(1.0).timeout.connect(p.queue_free)


## Shot: a mist on the wound, droplets back towards the shooter and out the far side, and a
## couple of splats on the ground around.
static func gunshot(parent: Node, pos: Vector3, dir: Vector3) -> void:
	mist(parent, pos)
	spray(parent, pos, -dir + Vector3.UP * 0.4, 8, 1.8)
	spray(parent, pos, dir + Vector3.UP * 0.2, 14, 3.0)
	for i in 1 + int(_rng.randf() < 0.5):
		var off := dir * _rng.randf_range(0.3, 1.4) + Vector3(_rng.randf_range(-0.3, 0.3), 0, _rng.randf_range(-0.3, 0.3))
		splat(parent, pos + off, _rng.randf_range(0.35, 0.8))


## Run over: a big spray and a smear of splats along the way the car went.
static func run_over(parent: Node, pos: Vector3, vel: Vector3) -> void:
	var dir := Vector3(vel.x, 0, vel.z).normalized()
	mist(parent, pos + Vector3.UP * 0.9, 0.45)
	spray(parent, pos + Vector3.UP * 0.8, dir + Vector3.UP * 0.5, 26, 5.0)
	for i in 3:
		splat(parent, pos + dir * (i * 0.9 + _rng.randf_range(0.0, 0.6)), _rng.randf_range(0.6, 1.1))


static func _keep(d: Decal, fades := true) -> void:
	_decals = _decals.filter(func(x: Variant) -> bool: return is_instance_valid(x))
	_decals.append(d)
	while _decals.size() > MAX_DECALS:
		var old: Variant = _decals.pop_front()
		if is_instance_valid(old):
			(old as Node).queue_free()
	if not fades:
		return
	var tw := d.create_tween()
	tw.tween_interval(LIFE)
	tw.tween_property(d, "modulate:a", 0.0, 4.0)
	tw.tween_callback(d.queue_free)


## A few blotch shapes: a round middle with lobes and drops round the edge.
static func _texture() -> Texture2D:
	if _tex.is_empty():
		var rng := RandomNumberGenerator.new()
		rng.seed = 7071
		for v in 4:
			var n := 128
			var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
			var lobes := []
			for k in 7:
				lobes.append([rng.randf() * TAU, rng.randf_range(0.08, 0.22)])
			var drops := []
			for k in 6:
				var a := rng.randf() * TAU
				var rr := rng.randf_range(0.36, 0.46)
				drops.append([Vector2(0.5, 0.5) + Vector2(cos(a), sin(a)) * rr, rng.randf_range(0.02, 0.045)])
			for y in n:
				for x in n:
					var p := Vector2((x + 0.5) / n, (y + 0.5) / n)
					var d := p - Vector2(0.5, 0.5)
					var ang := atan2(d.y, d.x)
					var edge := 0.24
					for l: Array in lobes:
						edge += l[1] * maxf(0.0, cos(ang - l[0])) ** 6
					var a := 1.0 - smoothstep(edge - 0.03, edge, d.length())
					for dr: Array in drops:
						a = maxf(a, 1.0 - smoothstep(dr[1] * 0.7, dr[1], p.distance_to(dr[0])))
					var shade := 0.75 + 0.25 * (1.0 - d.length() * 2.0)
					img.set_pixel(x, y, Color(RED.r * shade, RED.g, RED.b, a))
			_tex.append(ImageTexture.create_from_image(img))
	return _tex[_rng.randi() % _tex.size()]
