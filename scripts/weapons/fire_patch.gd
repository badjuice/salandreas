class_name FirePatch
extends Node3D
## A molotov's fire: a handful of flames scattered over the ground where it broke, burning
## for `burn` seconds and dying down at the end. Anyone standing in it burns: people catch
## fire and run (Pedestrian.ignite), the player loses health.

const TICK := 0.25
const FLAME_R := 0.9            # a flame burns what is this close to it
const VEHICLE_BURN := 38.0      # a tick to a car over the flames (of 1000: alight in ~5 s)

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
	Fx.placed(f)
	f._spread()
	GunSound.play_at(parent, at, "ignite", 0.0)
	return f


## Licking flames (the fire patches, the burning rag in flight, burning people): Fx.flames.
static func flame_particles(size: float, n: int, spread_r: float) -> CPUParticles3D:
	return Fx.flames(size * 1.3, n, spread_r)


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
		Fx.placed(fl)
	# black smoke off the burning fuel, embers drifting up
	if not _flames.is_empty():
		var sm := Fx.smoke_column(1.4, 14, 0.85, 3.2)
		add_child(sm)
		sm.position = Vector3.UP * 1.0
		var em := Fx.embers(10, radius * 0.6)
		add_child(em)
		em.position = Vector3.UP * 0.4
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
			var cp := c as CPUParticles3D
			if not cp.has_meta("s0"):
				cp.set_meta("s0", cp.scale_amount_max)
			cp.scale_amount_max = float(cp.get_meta("s0")) * (0.9 * fade + 0.1)
			if fade < 0.3:
				cp.emitting = false
	_tick -= delta
	if _tick > 0.0:
		return
	_tick = TICK
	for n in get_tree().get_nodes_in_group("pedestrians"):
		var ped := n as Pedestrian
		if ped and _in_flames(ped.global_position):
			ped.ignite(global_position)
	# a car parked over the fire: its paint and tyres burn, then the car catches fire
	for n in get_tree().get_nodes_in_group("vehicles"):
		var v := n as Vehicle
		if v and v.global_position.distance_squared_to(global_position) < (radius + 2.5) * (radius + 2.5) and _under_car(v):
			v.take_hit(VEHICLE_BURN, by, "fire")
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


## A flame under or right beside the car's body.
func _under_car(v: Vehicle) -> bool:
	var hs: Vector3 = v.get_meta("half_size", Vector3(0.9, 0.9, 2.4))
	for f in _flames:
		var lp := v.to_local(f)
		if absf(lp.x) < hs.x + 0.6 and absf(lp.z) < hs.z + 0.6 and lp.y < hs.y * 2.0 + 0.5 and lp.y > -1.5:
			return true
	return false
