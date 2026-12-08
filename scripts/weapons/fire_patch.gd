class_name FirePatch
extends Node3D
## A molotov's fire: a handful of flames scattered over the ground where it broke, burning
## for `burn` seconds and dying down at the end. Anyone standing in it burns: people catch
## fire and run (Pedestrian.ignite), the player loses health.

const TICK := 0.25
const FLAME_R := 0.9            # a flame burns what is this close to it

var radius := 3.0
var damage := 6.0               # per tick to the player
var burn := 9.0
var by: Node3D

var _t := 0.0
var _tick := 0.0
var _flames: Array[Vector3] = []
var _light: OmniLight3D


static func ignite(parent: Node, at: Vector3, r: float, dmg: float, seconds: float, who: Node3D) -> FirePatch:
	var f := FirePatch.new()
	f.radius = r
	f.damage = dmg
	f.burn = seconds
	f.by = who
	f.name = "Fire"
	parent.add_child(f)
	f.global_position = at
	f._spread()
	GunSound.play_at(parent, at, "ignite", 0.0)
	return f


## Hot flickering puffs rising: the flames (also the burning rag in flight, burning people).
static func flame_particles(size: float, n: int, spread_r: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.layers = 2              # not render layer 1: decals (scorch, holes) skip it
	p.amount = n
	p.lifetime = 0.55
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = spread_r
	p.direction = Vector3.UP
	p.spread = 12.0
	p.gravity = Vector3(0, 2.5, 0)
	p.initial_velocity_min = 0.4
	p.initial_velocity_max = 1.1
	p.scale_amount_min = size * 0.6
	p.scale_amount_max = size * 1.2
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.6))
	curve.add_point(Vector2(0.3, 1.0))
	curve.add_point(Vector2(1, 0.1))
	p.scale_amount_curve = curve
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1.0, 0.92, 0.45, 0.0))
	ramp.add_point(0.08, Color(1.0, 0.85, 0.3, 0.95))
	ramp.add_point(0.45, Color(1.0, 0.42, 0.04, 0.9))
	ramp.add_point(0.8, Color(0.55, 0.12, 0.02, 0.5))
	ramp.set_color(ramp.get_point_count() - 1, Color(0.15, 0.1, 0.08, 0.0))
	p.color_ramp = ramp
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = Explosion._puff_texture()
	m.proximity_fade_enabled = true    # soft edges where the quads cut into the ground
	m.proximity_fade_distance = 0.6
	m.disable_fog = true
	q.material = m
	p.mesh = q
	p.emitting = true
	return p


## Flames dropped onto the ground around the break, more of them near the middle.
func _spread() -> void:
	var space := get_world_3d().direct_space_state
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	for i in 7:
		var a := rng.randf() * TAU
		var d := radius * sqrt(rng.randf()) * (0.3 if i == 0 else 1.0)
		var p := global_position + Vector3(cos(a) * d, 1.5, sin(a) * d)
		var r := space.intersect_ray(PhysicsRayQueryParameters3D.create(p, p + Vector3.DOWN * 5.0, 1))
		if r.is_empty():
			continue
		var at: Vector3 = r.position
		_flames.append(at)
		var fl := flame_particles(rng.randf_range(0.5, 0.8), 14, 0.35)
		add_child(fl)
		fl.global_position = at + Vector3.UP * 0.15
	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.55, 0.2)
	_light.light_energy = 3.0
	_light.omni_range = radius * 2.5
	add_child(_light)
	_light.position = Vector3.UP * 1.0


func _physics_process(delta: float) -> void:
	_t += delta
	var left := burn - _t
	if left <= 0.0:
		queue_free()
		return
	var fade := clampf(left / 2.0, 0.0, 1.0)
	_light.light_energy = (2.4 + sin(_t * 23.0) * 0.5 + sin(_t * 37.0) * 0.3) * fade
	for c in get_children():
		if c is CPUParticles3D:
			(c as CPUParticles3D).scale_amount_max = 0.9 * fade + 0.1
	_tick -= delta
	if _tick > 0.0:
		return
	_tick = TICK
	for n in get_tree().get_nodes_in_group("pedestrians"):
		var ped := n as Pedestrian
		if ped and _in_flames(ped.global_position):
			ped.ignite(global_position)
	var pl := get_tree().get_first_node_in_group("player") as Player
	if pl and not pl.in_vehicle() and _in_flames(pl.global_position):
		pl.stats.damage(damage, "fire")


func _in_flames(p: Vector3) -> bool:
	if p.distance_squared_to(global_position) > (radius + FLAME_R) * (radius + FLAME_R):
		return false
	for f in _flames:
		if absf(p.y - f.y) < 2.0 and Vector2(p.x - f.x, p.z - f.z).length() < FLAME_R:
			return true
	return false
