class_name Explosion
extends RefCounted
## Something blowing up (a grenade, a car): everything within `radius` is hurt and thrown,
## falling off with distance (people go down as ragdolls, cars and crates are shoved and
## lifted, and cars take damage: a car close to a blast catches fire, GTA's chain reactions),
## everyone in earshot runs. Effects, in layers (Fx sprite sheets): a white-hot flash, the
## fireball (bright licks over a darker rolling body), a column of black smoke that hangs and
## drifts, a ring of sand thrown out along the ground, a flat shockwave, sparks and debris
## flying, a flash of light, a scorch mark, the boom; close by the camera shakes and the view
## kicks out.

const MASK := 2 | 4 | 8 | 16 | 32
const VEHICLE_DAMAGE := 7.0      # x the blast's damage to a vehicle (a grenade at a car's side sets it alight)


## `vehicle_mult`: x damage to vehicles (0: the caller hurts vehicles itself, as a car going up
## does; they are still pushed).
static func explode(parent: Node, pos: Vector3, radius: float, damage: float, by: Node3D,
		vehicle_mult := VEHICLE_DAMAGE) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var world := (parent.get_viewport() as Viewport).world_3d if parent.get_viewport() else null
	if world == null:
		return
	var q := PhysicsShapeQueryParameters3D.new()
	var sph := SphereShape3D.new()
	sph.radius = radius
	q.shape = sph
	q.transform = Transform3D(Basis(), pos)
	q.collision_mask = MASK
	var done := {}
	for hit in world.direct_space_state.intersect_shape(q, 64):
		var c: Object = hit.collider
		if c == null:
			continue
		var target: Node = Gunplay.hittable(c)
		var key: Object = target if target else c
		if done.has(key):
			continue
		done[key] = true
		var cp: Vector3 = (c as Node3D).global_position if c is Node3D else pos
		var d := cp.distance_to(pos)
		var f := clampf(1.0 - d / radius, 0.0, 1.0)
		if f <= 0.0:
			continue
		var away := cp - pos
		away.y = 0.0
		away = away.normalized() if away.length() > 0.01 else Vector3.FORWARD
		if c is Player:
			var p := c as Player
			p.stats.damage(damage * f, "explosion")
			if f > 0.2 and not p.stats.is_dead() and not p.in_vehicle():
				p.start_ragdoll(away * 9.0 * f + Vector3.UP * 6.0 * f)
		elif target is Pedestrian:
			(target as Pedestrian).blast(pos, damage * f, f)
		elif c is RigidBody3D:
			var rb := c as RigidBody3D
			var push := rb.mass * (7.0 if rb is Vehicle else 9.0) * f
			if rb is Vehicle:
				rb.freeze = false
				if vehicle_mult > 0.0:
					# measured to the nearest point of the body, not its middle: a grenade against
					# the door is right at it
					var fb := clampf(1.0 - VehicleDamage.box_distance(rb as Vehicle, pos) / radius, 0.0, 1.0)
					(rb as Vehicle).take_hit(damage * fb * vehicle_mult, by, "explosion")
			rb.apply_impulse(away * push + Vector3.UP * push * 0.8, (pos - rb.global_position) * 0.3)
		elif c is PhysicalBone3D:
			(c as PhysicalBone3D).apply_impulse((away + Vector3.UP) * 40.0 * f)
		elif target:
			target.call("take_hit", damage * f, by, "explosion")
	for n in parent.get_tree().get_nodes_in_group("pedestrians"):
		var ped := n as Pedestrian
		if ped and ped.global_position.distance_squared_to(pos) < 80.0 * 80.0:
			ped.hear_gunshot(pos)
	var cam := parent.get_viewport().get_camera_3d()
	if cam:
		var rig := cam.get_parent()
		while rig and not (rig is CameraRig):
			rig = rig.get_parent()
		if rig:
			var near := clampf(1.0 - cam.global_position.distance_to(pos) / (radius * 6.0 + 15.0), 0.0, 1.0)
			(rig as CameraRig).shake(near)
			(rig as CameraRig).punch(9.0 * near * near)
	_effects(parent, pos, radius)
	GunSound.play_at(parent, pos, "explosion", 4.0)


static func _effects(parent: Node, pos: Vector3, radius: float) -> void:
	var k := radius / 7.0          # a grenade is 1, a car ~1.3
	# 1. the flash: a white-hot core for a few frames
	var core := Fx.particles("burst", 8, 0.28, Vector2(3.5 * k, 5.5 * k))
	_burst(core, radius * 0.15, 0.5, 1.5)
	core.color_ramp = _ramp([[0, Color(1, 1, 0.92, 1)], [0.4, Color(1, 0.85, 0.5, 0.9)], [1, Color(1, 0.5, 0.15, 0)]])
	_add(parent, core, pos + Vector3.UP * 0.8 * k, 0.6)
	# 2. the fireball: bright licks thrown up and out, growing as they burn out
	var fire := Fx.particles("burst", 26, 0.95, Vector2(1.8 * k, 3.2 * k))
	_burst(fire, radius * 0.22, radius * 0.45, radius * 1.15)
	fire.direction = Vector3.UP
	fire.spread = 70.0
	fire.gravity = Vector3(0, 3.0, 0)
	fire.damping_min = 3.0
	fire.damping_max = 5.0
	fire.scale_amount_curve = _grow(0.5, 1.4)
	fire.color_ramp = _ramp([[0, Color(1, 0.85, 0.5, 1)], [0.12, Color(1, 0.55, 0.12, 1)], [0.4, Color(0.95, 0.3, 0.04, 0.85)],
		[0.75, Color(0.55, 0.1, 0.02, 0.4)], [1, Color(0.2, 0.05, 0.02, 0)]])
	_add(parent, fire, pos + Vector3.UP * 0.6 * k, 1.3)
	# 3. its dark rolling body: orange turning to soot, rising
	var body := Fx.particles("burst_alpha", 18, 1.7, Vector2(2.0 * k, 3.4 * k))
	_burst(body, radius * 0.25, radius * 0.3, radius * 0.8)
	body.direction = Vector3.UP
	body.spread = 60.0
	body.gravity = Vector3(0, 2.6, 0)
	body.damping_min = 2.5
	body.damping_max = 4.0
	body.scale_amount_curve = _grow(0.6, 1.6)
	body.color_ramp = _ramp([[0, Color(1, 0.5, 0.1, 0)], [0.06, Color(1, 0.42, 0.06, 0.95)], [0.3, Color(0.5, 0.15, 0.04, 0.9)],
		[0.6, Color(0.12, 0.1, 0.09, 0.7)], [1, Color(0.18, 0.17, 0.16, 0)]])
	_add(parent, body, pos + Vector3.UP * 0.8 * k, 2.0)
	# 4. the smoke column: black, slow, hanging and drifting with the wind
	var smoke := Fx.particles("smoke", 22, 6.5, Vector2(2.4 * k, 4.2 * k))
	smoke.one_shot = true
	smoke.explosiveness = 0.75
	smoke.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	smoke.emission_sphere_radius = radius * 0.3
	smoke.direction = Vector3.UP
	smoke.spread = 25.0
	smoke.initial_velocity_min = 2.0
	smoke.initial_velocity_max = 4.5
	smoke.damping_min = 0.6
	smoke.damping_max = 1.0
	smoke.gravity = Vector3(0.5, 0.9, 0.2)
	smoke.scale_amount_curve = _grow(0.5, 2.2)
	# faded in late: it comes out of the fireball, not in front of it
	smoke.color_ramp = _ramp([[0, Color(0.12, 0.11, 0.1, 0)], [0.1, Color(0.12, 0.11, 0.1, 0)], [0.22, Color(0.16, 0.15, 0.14, 0.7)],
		[0.6, Color(0.32, 0.31, 0.3, 0.4)], [1, Color(0.5, 0.49, 0.47, 0)]])
	smoke.emitting = true
	_add(parent, smoke, pos + Vector3.UP * 1.2 * k, 7.0)
	# 5. sand thrown out in a ring along the ground
	var dust := Fx.particles("dust", 20, 1.8, Vector2(1.6 * k, 2.8 * k))
	dust.one_shot = true
	dust.explosiveness = 1.0
	dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	dust.emission_ring_axis = Vector3.UP
	dust.emission_ring_radius = radius * 0.3
	dust.emission_ring_inner_radius = radius * 0.2
	dust.emission_ring_height = 0.1
	dust.direction = Vector3.UP
	dust.spread = 20.0
	dust.initial_velocity_min = 0.5
	dust.initial_velocity_max = 1.5
	dust.radial_accel_min = radius * 3.0
	dust.radial_accel_max = radius * 5.0
	dust.damping_min = radius * 1.2
	dust.damping_max = radius * 1.8
	dust.gravity = Vector3(0, 0.3, 0)
	dust.scale_amount_curve = _grow(0.4, 1.8)
	dust.color_ramp = _ramp([[0, Color(0.85, 0.74, 0.56, 0)], [0.08, Color(0.85, 0.74, 0.56, 0.7)], [1, Color(0.88, 0.8, 0.66, 0)]])
	dust.emitting = true
	_add(parent, dust, pos + Vector3.UP * 0.3, 2.2)
	# 6. sparks and burning bits
	_add(parent, Fx.spark_burst(int(40 * k), radius * 3.0, 1.1), pos + Vector3.UP * 0.5, 1.4)
	debris(parent, pos, Color(0.2, 0.18, 0.16), int(26 * k), radius * 1.7)
	# 7. the shockwave: a pale ring racing out over the ground
	_shockwave(parent, pos, radius)
	# 8. light: a hard flash, flickering down
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.62, 0.28)
	l.light_energy = 16.0
	l.omni_range = radius * 3.0
	l.shadow_enabled = false
	parent.add_child(l)
	l.global_position = pos + Vector3.UP * 1.5
	Fx.placed(l)
	var tw := l.create_tween()
	tw.tween_property(l, "light_energy", 5.0, 0.12)
	tw.tween_property(l, "light_energy", 7.0, 0.08)
	tw.tween_property(l, "light_energy", 0.0, 0.7).set_ease(Tween.EASE_OUT)
	tw.tween_callback(l.queue_free)
	# 9. scorch mark on the ground
	var r := parent.get_viewport().world_3d.direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(pos + Vector3.UP, pos + Vector3.DOWN * 3.0, 1))
	if not r.is_empty():
		var dcl := Decal.new()
		dcl.texture_albedo = _scorch_texture()
		dcl.size = Vector3(radius * 0.9, 1.0, radius * 0.9)
		dcl.cull_mask = 1
		dcl.rotation.y = randf() * TAU
		parent.add_child(dcl)
		dcl.global_position = r.position
		Fx.placed(dcl)
		_free_later(dcl, 60.0)


static func _burst(p: CPUParticles3D, sphere: float, v0: float, v1: float) -> void:
	p.one_shot = true
	p.explosiveness = 1.0
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = maxf(0.05, sphere)
	p.direction = Vector3.UP
	p.spread = 180.0
	p.initial_velocity_min = v0
	p.initial_velocity_max = v1
	p.damping_min = 2.0
	p.damping_max = 4.0
	p.emitting = true


## Into the world at `at`. (Physics interpolation is on: without the reset a one-shot burst
## would go off at the interpolated old position, the world's origin, for its first frame.)
static func _add(parent: Node, p: Node3D, at: Vector3, life: float) -> void:
	parent.add_child(p)
	p.global_position = at
	Fx.placed(p)
	_free_later(p, life)


## A colour ramp from [[offset, colour], ...] (first and last set on the two default points,
## the rest added between).
static func _ramp(points: Array) -> Gradient:
	var g := Gradient.new()
	g.set_offset(1, float(points[-1][0]))
	g.set_color(1, points[-1][1])
	g.set_offset(0, float(points[0][0]))
	g.set_color(0, points[0][1])
	for i in range(1, points.size() - 1):
		g.add_point(float(points[i][0]), points[i][1])
	return g


static func _grow(a: float, b: float) -> Curve:
	var c := Curve.new()
	c.max_value = maxf(a, b)
	c.add_point(Vector2(0, a), 0.0, (b - a) * 2.0)
	c.add_point(Vector2(1, b))
	return c


static func _shockwave(parent: Node, pos: Vector3, radius: float) -> void:
	var mi := MeshInstance3D.new()
	var q := PlaneMesh.new()
	q.size = Vector2.ONE * 2.0
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_texture = Fx.tex("ring")
	m.albedo_color = Color(1.0, 0.85, 0.65, 0.8)
	m.disable_fog = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	q.material = m
	mi.mesh = q
	mi.layers = 2
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	mi.global_position = pos + Vector3.UP * 0.25
	Fx.placed(mi)
	mi.scale = Vector3.ONE * 0.5
	var tw := mi.create_tween().set_parallel()
	tw.tween_property(mi, "scale", Vector3.ONE * radius * 1.6, 0.4).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(m, "albedo_color:a", 0.0, 0.4).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(mi.queue_free)


## Bits flying out: grit for a blast, green glass for a bottle.
static func debris(parent: Node, pos: Vector3, col: Color, n: int, speed: float) -> void:
	# little tumbling chunks (lit, so they read as solid bits), not flat specks
	var p := CPUParticles3D.new()
	p.layers = 2
	p.one_shot = true
	p.explosiveness = 0.95
	p.amount = maxi(1, n)
	p.lifetime = 1.4
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.15
	p.direction = Vector3.UP
	p.spread = 70.0
	p.gravity = Vector3(0, -12.0, 0)
	p.initial_velocity_min = speed * 0.4
	p.initial_velocity_max = speed
	p.damping_min = 0.2
	p.damping_max = 0.6
	p.angle_min = -180.0
	p.angle_max = 180.0
	p.angular_velocity_min = -720.0
	p.angular_velocity_max = 720.0
	p.scale_amount_min = 0.03
	p.scale_amount_max = 0.09
	p.color = col
	var hue := Gradient.new()
	hue.set_color(0, Color(1, 1, 1))
	hue.set_color(1, Color(0.7, 0.7, 0.7))
	p.color_initial_ramp = hue
	var b := BoxMesh.new()
	b.size = Vector3(1.0, 0.55, 0.8)
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.9
	b.material = m
	p.mesh = b
	p.emitting = true
	parent.add_child(p)
	p.global_position = pos
	Fx.placed(p)
	_free_later(p, 1.6)


static func _particles(n: int, life: float, size: Vector2, sphere: float, gravity: Vector3, add: bool) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.layers = 2              # not render layer 1: decals (scorch, holes) skip it
	p.one_shot = true
	p.emitting = true
	p.amount = n
	p.lifetime = life
	p.explosiveness = 0.95
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = maxf(0.05, sphere * 0.3)
	p.direction = Vector3.UP
	p.spread = 180.0
	p.initial_velocity_min = sphere * 0.6
	p.initial_velocity_max = sphere * 1.6
	p.damping_min = 2.0
	p.damping_max = 4.0
	p.gravity = gravity
	p.scale_amount_min = size.x
	p.scale_amount_max = size.y
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _puff_texture()
	m.proximity_fade_enabled = true    # soft edges where the quads cut into the ground
	m.proximity_fade_distance = 0.6
	if add:
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	if add:
		m.disable_fog = true      # fire glows through the dust haze
	q.material = m
	p.mesh = q
	return p


static func _free_later(n: Node, t: float) -> void:
	n.get_tree().create_timer(t).timeout.connect(func() -> void:
		if is_instance_valid(n): n.queue_free())


static var _puff: Texture2D
static var _scorch: Texture2D


static func _puff_texture() -> Texture2D:
	if _puff:
		return _puff
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(0.5, 0.0)
	t.width = 64
	t.height = 64
	_puff = t
	return t


static func _scorch_texture() -> Texture2D:
	if _scorch:
		return _scorch
	var n := 64
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for y in n:
		for x in n:
			var v := Vector2(x - n * 0.5 + 0.5, y - n * 0.5 + 0.5)
			var d := v.length() / (n * 0.5)
			var wob := 0.15 * sin(v.angle() * 7.0) + rng.randf_range(-0.08, 0.08)
			var a := clampf(1.0 - (d + wob * d) * 1.05, 0.0, 1.0)
			img.set_pixel(x, y, Color(0.05, 0.04, 0.035, a * 0.85))
	_scorch = ImageTexture.create_from_image(img)
	return _scorch
