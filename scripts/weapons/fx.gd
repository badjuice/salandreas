class_name Fx
extends RefCounted
## Shared particle looks for fire, smoke and explosions, on the game's own sprite sheets
## (tools/make_fx.py, assets/textures/fx/): billowing puffs, a licking-flame flipbook, fiery
## bursts, spark streaks and the shockwave ring. Everything is white in the textures and gets
## its colour from the particle's colour ramp.

const TEX := "res://assets/textures/fx/%s.png"

static var _mats := {}
static var _tex := {}


## After adding an effect to the tree and moving it into place: no interpolation from where it
## was, and a burst that already went off (particles emit as soon as they enter the tree, at
## the old transform) goes off again here.
static func placed(n: Node3D) -> void:
	n.reset_physics_interpolation()
	if n is CPUParticles3D and (n as CPUParticles3D).emitting:
		(n as CPUParticles3D).restart()


static func tex(name: String) -> Texture2D:
	if not _tex.has(name):
		_tex[name] = load(TEX % name) if ResourceLoader.exists(TEX % name) else Explosion._puff_texture()
	return _tex[name]


## kind: "smoke" (puffs, alpha), "dust" (puffs, alpha, fogged), "fire" (flame flipbook,
## additive), "burst" (fiery blobs, additive), "burst_alpha" (blobs, alpha: the dark body of a
## fireball), "spark" (streaks along the velocity, additive).
static func material(kind: String) -> StandardMaterial3D:
	if _mats.has(kind):
		return _mats[kind]
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true        # (without it every particle is drawn 1 m across)
	m.vertex_color_use_as_albedo = true
	m.proximity_fade_enabled = true      # soft where the quads cut into the ground
	m.proximity_fade_distance = 0.5
	match kind:
		"smoke", "dust":
			m.albedo_texture = tex("puffs")
			m.particles_anim_h_frames = 2
			m.particles_anim_v_frames = 2
			m.particles_anim_loop = false
		"fire":
			m.albedo_texture = tex("flame")
			m.particles_anim_h_frames = 4
			m.particles_anim_v_frames = 4
			m.particles_anim_loop = true
			# blended, not added: additive flames wash out to white over the bright sand
			m.disable_fog = true
		"burst", "burst_alpha":
			m.albedo_texture = tex("burst")
			m.particles_anim_h_frames = 2
			m.particles_anim_v_frames = 2
			if kind == "burst":
				m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
			m.disable_fog = true
		"spark":
			m.albedo_texture = tex("spark")
			m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
			m.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y   # turns round its velocity
			m.disable_fog = true
			m.proximity_fade_enabled = false
	if kind == "smoke":
		m.disable_fog = false
	_mats[kind] = m
	return m


## A particle system of `kind` (see material()). One-shot bursts set `one_shot` themselves.
static func particles(kind: String, n: int, life: float, size: Vector2) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.layers = 2              # not render layer 1: decals (scorch, holes) skip it
	p.amount = n
	p.lifetime = life
	p.scale_amount_min = size.x
	p.scale_amount_max = size.y
	var q := QuadMesh.new()
	q.size = Vector2(1, 2) if kind == "spark" else (Vector2(1, 1.4) if kind == "fire" else Vector2.ONE)
	q.material = material(kind)
	p.mesh = q
	match kind:
		"smoke", "dust", "burst", "burst_alpha":
			# a random puff of the four, slowly turning
			p.anim_offset_min = 0.0
			p.anim_offset_max = 1.0
			p.anim_speed_min = 0.0
			p.anim_speed_max = 0.0
			p.angle_min = -180.0
			p.angle_max = 180.0
			p.angular_velocity_min = -25.0
			p.angular_velocity_max = 25.0
		"fire":
			p.anim_offset_min = 0.0
			p.anim_offset_max = 1.0
			p.anim_speed_min = 1.0
			p.anim_speed_max = 1.6
			p.angle_min = -10.0
			p.angle_max = 10.0
		"spark":
			p.particle_flag_align_y = true
	return p


## Flames licking up from a spot (a fire patch, a burning car, a burning person). `size` the
## height of a flame in metres, `spread_r` how wide the bed of flames is.
static func flames(size: float, n: int, spread_r: float) -> CPUParticles3D:
	var p := particles("fire", n, 0.7, Vector2(size * 0.7, size * 1.2))
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = spread_r
	p.direction = Vector3.UP
	p.spread = 8.0
	p.gravity = Vector3(0, 1.8, 0)
	p.initial_velocity_min = 0.3
	p.initial_velocity_max = 0.9
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.45))
	curve.add_point(Vector2(0.25, 1.0))
	curve.add_point(Vector2(1, 0.35))
	p.scale_amount_curve = curve
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1.0, 0.92, 0.55, 0.0))
	ramp.add_point(0.08, Color(1.0, 0.85, 0.42, 0.95))
	ramp.add_point(0.35, Color(1.0, 0.55, 0.12, 0.92))
	ramp.add_point(0.7, Color(0.85, 0.24, 0.04, 0.7))
	ramp.set_color(ramp.get_point_count() - 1, Color(0.3, 0.08, 0.03, 0.0))
	p.color_ramp = ramp
	p.emitting = true
	return p


## Smoke rising off a fire or a wreck: `dark` 0 grey-white .. 1 black, puffs `size` metres.
static func smoke_column(size: float, n: int, dark: float, life := 3.0) -> CPUParticles3D:
	var p := particles("smoke", n, life, Vector2(size * 0.7, size * 1.1))
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = size * 0.25
	p.direction = Vector3.UP
	p.spread = 14.0
	p.gravity = Vector3(0.35, 1.2, 0.15)       # a little drift with the trade wind
	p.initial_velocity_min = 0.8
	p.initial_velocity_max = 1.6
	p.damping_min = 0.4
	p.damping_max = 0.8
	var curve := Curve.new()
	curve.max_value = 3.0
	curve.add_point(Vector2(0, 0.5))
	curve.add_point(Vector2(1, 3.0))
	p.scale_amount_curve = curve
	p.color_ramp = smoke_ramp(dark, 0.55)
	p.emitting = true
	return p


static func smoke_ramp(dark: float, alpha: float) -> Gradient:
	var c := Color(0.78, 0.77, 0.75).lerp(Color(0.09, 0.085, 0.08), dark)
	var g := Gradient.new()
	g.set_color(0, Color(c, 0.0))
	g.add_point(0.12, Color(c, alpha))
	g.add_point(0.6, Color(c.lightened(0.15), alpha * 0.6))
	g.set_color(g.get_point_count() - 1, Color(c.lightened(0.3), 0.0))
	return g


## Glowing embers drifting up out of a fire.
static func embers(n: int, spread_r: float) -> CPUParticles3D:
	var p := particles("spark", n, 1.6, Vector2(0.025, 0.05))
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = spread_r
	p.direction = Vector3.UP
	p.spread = 30.0
	p.gravity = Vector3(0.3, 1.5, 0.1)
	p.initial_velocity_min = 0.6
	p.initial_velocity_max = 2.2
	p.color_ramp = _ember_ramp()
	p.emitting = true
	return p


static func _ember_ramp() -> Gradient:
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 0.85, 0.4, 1.0))
	g.add_point(0.5, Color(1.0, 0.45, 0.1, 0.9))
	g.set_color(1, Color(0.6, 0.1, 0.02, 0.0))
	return g


## A one-shot shower of hot spark streaks (an explosion, a bullet on metal).
static func spark_burst(n: int, speed: float, life := 0.9) -> CPUParticles3D:
	var p := particles("spark", n, life, Vector2(0.04, 0.09))
	p.one_shot = true
	p.explosiveness = 1.0
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.3
	p.direction = Vector3.UP
	p.spread = 85.0
	p.gravity = Vector3(0, -9.8, 0)
	p.initial_velocity_min = speed * 0.35
	p.initial_velocity_max = speed
	p.damping_min = 0.5
	p.damping_max = 1.5
	p.color_ramp = _ember_ramp()
	p.emitting = true
	return p
