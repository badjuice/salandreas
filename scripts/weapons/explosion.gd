class_name Explosion
extends RefCounted
## A grenade going off: everything within `radius` is hurt and thrown, falling off with
## distance (people go down as ragdolls, cars and crates are shoved and lifted), glass breaks,
## everyone in earshot runs. Effects: a fireball, a flash of light, smoke that hangs, debris,
## a scorch mark, the boom, and the camera shakes when close.

const MASK := 2 | 4 | 8 | 16 | 32


static func explode(parent: Node, pos: Vector3, radius: float, damage: float, by: Node3D) -> void:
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
			(rig as CameraRig).shake(clampf(1.0 - cam.global_position.distance_to(pos) / 45.0, 0.0, 1.0))
	_effects(parent, pos, radius)
	GunSound.play_at(parent, pos, "explosion", 4.0)


static func _effects(parent: Node, pos: Vector3, radius: float) -> void:
	# fireball: big hot puffs that rise and darken
	var fire := _particles(46, 0.9, Vector2(2.0, 3.6), radius * 0.9, Vector3(0, 2.5, 0), false)
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1.0, 0.85, 0.45, 1.0))
	ramp.add_point(0.12, Color(1.0, 0.55, 0.1, 1.0))
	ramp.add_point(0.4, Color(0.95, 0.35, 0.05, 0.75))
	ramp.add_point(0.7, Color(0.5, 0.42, 0.36, 0.25))
	ramp.set_color(ramp.get_point_count() - 1, Color(0.55, 0.53, 0.5, 0.0))
	fire.color_ramp = ramp
	((fire.mesh as QuadMesh).material as StandardMaterial3D).disable_fog = true
	parent.add_child(fire)
	fire.global_position = pos
	_free_later(fire, 1.2)
	# smoke: slow, grey, hangs around
	# (spread out and faded in late: stacked dark puffs in the first frames read as a black disc)
	var smoke := _particles(18, 5.0, Vector2(1.6, 3.4), 2.5, Vector3(0.4, 0.9, 0.2), false)
	smoke.explosiveness = 1.0     # all at once (late-born puffs drew as a dark blob), faded in by the ramp
	smoke.emission_sphere_radius = radius * 0.45
	smoke.initial_velocity_min = 1.0
	smoke.initial_velocity_max = 3.0
	smoke.damping_min = 0.5
	smoke.damping_max = 1.0
	var sr := Gradient.new()
	sr.set_color(0, Color(0.42, 0.4, 0.37, 0.0))
	sr.add_point(0.12, Color(0.42, 0.4, 0.37, 0.0))
	sr.add_point(0.3, Color(0.55, 0.53, 0.5, 0.16))
	sr.set_color(sr.get_point_count() - 1, Color(0.7, 0.68, 0.66, 0.0))
	smoke.color_ramp = sr
	parent.add_child(smoke)
	smoke.global_position = pos + Vector3.UP * 0.6
	# the bright core: an additive flash
	var core := _particles(10, 0.25, Vector2(2.5, 4.0), radius * 0.4, Vector3.ZERO, true)
	var cr := Gradient.new()
	cr.set_color(0, Color(1.0, 0.9, 0.6, 1.0))
	cr.set_color(1, Color(1.0, 0.5, 0.1, 0.0))
	core.color_ramp = cr
	parent.add_child(core)
	core.global_position = pos + Vector3.UP * 0.5
	_free_later(core, 0.6)
	_free_later(smoke, 6.0)
	debris(parent, pos, Color(0.35, 0.3, 0.26), 24, 9.0)
	# light
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.65, 0.3)
	l.light_energy = 10.0
	l.omni_range = radius * 2.5
	parent.add_child(l)
	l.global_position = pos + Vector3.UP * 1.0
	var tw := l.create_tween()
	tw.tween_property(l, "light_energy", 0.0, 0.5)
	tw.tween_callback(l.queue_free)
	# scorch mark on the ground
	var r := parent.get_viewport().world_3d.direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(pos + Vector3.UP, pos + Vector3.DOWN * 3.0, 1))
	if not r.is_empty():
		var dcl := Decal.new()
		dcl.texture_albedo = _scorch_texture()
		dcl.size = Vector3(radius * 0.8, 1.0, radius * 0.8)
		dcl.cull_mask = 1
		parent.add_child(dcl)
		dcl.global_position = r.position
		_free_later(dcl, 60.0)


## Bits flying out: grit for a blast, green glass for a bottle.
static func debris(parent: Node, pos: Vector3, col: Color, n: int, speed: float) -> void:
	var p := _particles(n, 1.0, Vector2(0.03, 0.07), 0.1, Vector3(0, -9.8, 0), false)
	p.initial_velocity_min = speed * 0.4
	p.initial_velocity_max = speed
	p.spread = 70.0
	p.color = col
	p.color_ramp = null
	(p.mesh.surface_get_material(0) as StandardMaterial3D).vertex_color_use_as_albedo = true
	parent.add_child(p)
	p.global_position = pos
	_free_later(p, 1.5)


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
