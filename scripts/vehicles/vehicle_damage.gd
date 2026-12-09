class_name VehicleDamage
extends Node3D
## A vehicle's health, GTA San Andreas style (1000 for a car; trucks tougher, the quad and the
## bike weaker): bullets, blasts, fire under it, hard crashes and hard landings take it down.
##   below 65 %   white smoke from the engine
##   below 40 %   black smoke, the engine down on power
##   below 25 %   the engine is on fire: the health burns away by itself and about BURN_TIME
##                seconds later it blows up (drivers in traffic jump out and run)
##   upside down  a car stuck on its roof with someone in it catches fire (GTA)
## Blowing up: a big explosion (that hurts and can set off the cars around it), the wreck
## thrown up and turned, charred black, glass gone, lights dead, burning for a while and
## smoking long after. Whoever was in it is blown out (the player) or killed (a driver).

const SMOKE_WHITE := 0.65
const SMOKE_BLACK := 0.40
const FIRE := 0.25
const BURN_TIME := 6.0          # seconds from catching fire to the bang
const CRASH_MIN := 7.0          # m/s of sudden change (a crash, a hard landing) before it hurts
const CRASH_DAMAGE := 22.0      # per m/s over that
const FLIP_TIME := 3.5          # seconds on its roof before it catches fire
const BLAST_RADIUS := 9.0
const BLAST_DAMAGE := 180.0
# a car going up and the cars around it, by the gap between the bodies (GTA chain reactions)
const CHAIN_NOW := 1.5          # m: closer than this the next car goes up at once
const CHAIN_FIRE := 5.0         # m: closer than this it catches fire (and goes up BURN_TIME later)
const CHAIN_HURT := 0.55        # beyond: this share of its health at CHAIN_FIRE, to 0 at BLAST_RADIUS
                                # (one blast alone leaves an unhurt car smoking, not burning)
const WRECK_FIRE := 14.0        # the wreck burns this long, then smokes
const WRECK_SMOKE := 45.0

signal caught_fire
signal exploded

var v: Vehicle
var max_health := 1000.0
var health := 1000.0
var burning := false
var burn_t := 0.0
var wrecked := false
var last_attacker: Node3D

var _prev_vel := Vector3.ZERO
var _vel_ok := false
var _flip_t := 0.0
var _smoke: CPUParticles3D
var _flames: Array[CPUParticles3D] = []
var _light: OmniLight3D
var _wreck_t := 0.0
var _engine_local := Vector3.ZERO


func setup(vehicle: Vehicle) -> void:
	v = vehicle
	max_health = float(v.spec.get("health", 1000.0))
	health = max_health
	var ep := v.get_node_or_null("EnginePoint") as Marker3D
	var hs: Vector3 = v.get_meta("half_size", Vector3(0.9, 0.9, 2.4))
	_engine_local = ep.position if ep else Vector3(0, hs.y * 1.2, -hs.z * 0.7)
	name = "Damage"


func fraction() -> float:
	return health / max_health


## Damage from anything: kind "bullet", "explosion", "fire", "crash".
func hurt(amount: float, by: Node3D, kind: String) -> void:
	if wrecked or amount <= 0.0:
		return
	if by:
		last_attacker = by
	if burning and kind != "explosion":
		return            # already on its way up
	health = maxf(0.0, health - amount)
	if kind == "explosion" and health <= 0.0 and not burning:
		# right in a blast: it goes up almost at once (GTA's chain reactions)
		_catch_fire()
		burn_t = BURN_TIME - randf_range(0.1, 0.35)
	elif fraction() <= FIRE and not burning:
		_catch_fire()
	_update_smoke()


func _physics_process(dt: float) -> void:
	if v == null:
		return
	if wrecked:
		_wreck_tick(dt)
		return
	# a crash or a hard landing: a sudden jump in velocity that gravity doesn't explain
	if not v.freeze and not v.sleeping:
		var vel := v.linear_velocity
		if _vel_ok:
			var dv := vel - _prev_vel - Vector3.DOWN * 9.8 * v.gravity_scale * dt
			var hit := dv.length()
			if hit > CRASH_MIN:
				hurt((hit - CRASH_MIN) * CRASH_DAMAGE, null, "crash")
				if v.driver is Player:
					var rig := (v.driver as Player).camera_rig
					if rig:
						rig.shake(clampf(hit / 30.0, 0.15, 0.7))
		_prev_vel = vel
		_vel_ok = true
	else:
		_vel_ok = false
	# GTA: stuck on its roof with someone still in it, it catches fire (an empty one waits to
	# be pushed back over)
	if not burning and v.driver != null and v.global_basis.y.y < -0.3 and v.linear_velocity.length() < 1.5 and not v.is_bike():
		_flip_t += dt
		if _flip_t > FLIP_TIME:
			health = minf(health, max_health * FIRE - 1.0)
			_catch_fire()
			_update_smoke()
	else:
		_flip_t = 0.0
	if burning:
		burn_t += dt
		health = maxf(0.0, health - max_health * FIRE / BURN_TIME * dt)
		if _light:
			_light.light_energy = 3.2 + sin(burn_t * 21.0) * 0.6 + sin(burn_t * 33.0) * 0.4
		if burn_t >= BURN_TIME:
			explode()


func _catch_fire() -> void:
	burning = true
	burn_t = 0.0
	v.freeze = false
	_flames_on(1.0)
	caught_fire.emit()
	# a traffic driver jumps out and runs (GTA)
	if v.ai and v.ai.has_method("bail_from_fire"):
		v.ai.call("bail_from_fire")


func _flames_on(size: float) -> void:
	if not _flames.is_empty():
		return
	var hs: Vector3 = v.get_meta("half_size", Vector3(0.9, 0.9, 2.4))
	var spots: Array[Vector3] = [_engine_local + Vector3.UP * 0.15]
	if not v.is_bike():
		spots.append(Vector3(0, 0.35, 0))      # under the body
	for i in spots.size():
		var f := Fx.flames(1.5 * size if i == 0 else 1.1 * size, 26 if i == 0 else 18, hs.x * (0.5 if i == 0 else 0.7))
		f.local_coords = false
		add_child(f)
		f.position = spots[i]
		_flames.append(f)
	var em := Fx.embers(12, hs.x * 0.6)
	em.local_coords = false
	add_child(em)
	em.position = _engine_local
	_flames.append(em)
	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.55, 0.2)
	_light.light_energy = 3.0
	_light.omni_range = 7.0
	add_child(_light)
	_light.position = _engine_local + Vector3.UP * 0.8


## Engine smoke by how hurt it is: none, white, black (and thick black while burning).
func _update_smoke() -> void:
	var f := fraction()
	var want := -1.0
	if wrecked or burning or f < SMOKE_BLACK:
		want = 1.0
	elif f < SMOKE_WHITE:
		want = 0.0
	if want < 0.0:
		if _smoke:
			_smoke.emitting = false
		return
	if _smoke == null:
		_smoke = Fx.smoke_column(0.9, 18, want, 2.2)
		_smoke.local_coords = false
		add_child(_smoke)
		_smoke.position = _engine_local + Vector3.UP * 0.35
	_smoke.color_ramp = Fx.smoke_ramp(want if not burning else 1.0, 0.5 if want < 0.5 else 0.7)
	if burning or wrecked:
		_smoke.amount = 28
		_smoke.scale_amount_max = 1.8
	_smoke.emitting = true


## The bang (a timer after catching fire, or a script).
func explode() -> void:
	if wrecked:
		return
	wrecked = true
	burning = false
	health = 0.0
	v.engine_dead = true
	v.throttle = 0.0
	v.freeze = false
	v.sleeping = false
	var at := v.global_transform * (Vector3.UP * 0.8)
	var who := v.driver
	# out of it first: the player blown out (and very likely WASTED), a driver killed
	if who is Player:
		(who as Player).call("blown_out_of_vehicle", v)
	elif v.ai and is_instance_valid(v.ai) and v.ai.has_method("eject"):
		var ped: Pedestrian = v.ai.call("eject", -v.global_basis.x)
		if ped:
			ped.blast(at, 400.0, 1.0)
	exploded.emit()
	var by := last_attacker if last_attacker else v
	# the effects go beside the "Vehicles" node, not in it: that one holds only vehicles
	var host := v.get_parent()
	if host and host.name == "Vehicles" and host.get_parent():
		host = host.get_parent()
	Explosion.explode(host, at, BLAST_RADIUS, BLAST_DAMAGE, by, 0.0)
	_chain(by)
	# thrown up and turned over a little (heavier on top of what the blast gave it)
	v.apply_central_impulse(Vector3.UP * v.mass * 2.5)
	v.apply_torque_impulse(Vector3(randf_range(-1, 1), randf_range(-0.4, 0.4), randf_range(-1, 1)) * v.mass * 1.6)
	_char()
	_clear_flames()
	_flames_on(1.25)
	_update_smoke()
	_wreck_t = 0.0


## The cars around this one when it goes up, by the gap between the two bodies: touching or
## nearly (CHAIN_NOW) they go up with it, close (CHAIN_FIRE) they catch fire and count down,
## further out (to BLAST_RADIUS) they're hurt less and less.
func _chain(by: Node3D) -> void:
	for n in v.get_tree().get_nodes_in_group("vehicles"):
		var o := n as Vehicle
		if o == null or o == v or o.is_wrecked():
			continue
		var gap := gap_between(v, o)
		if gap >= BLAST_RADIUS:
			continue
		var dmg: VehicleDamage = o.damage
		if dmg == null:
			continue
		if gap < CHAIN_NOW:
			o.take_hit(dmg.health + 1.0, by, "explosion")
		elif gap < CHAIN_FIRE:
			o.take_hit(maxf(dmg.health - dmg.max_health * FIRE * 0.9, 1.0), by, "explosion")
		else:
			o.take_hit(dmg.max_health * CHAIN_HURT * (BLAST_RADIUS - gap) / (BLAST_RADIUS - CHAIN_FIRE), by, "explosion")


## Distance from a point to the nearest point of a vehicle's body box.
static func box_distance(o: Vehicle, p: Vector3) -> float:
	var hs: Vector3 = o.get_meta("half_size", Vector3(0.9, 0.9, 2.4))
	var l := o.global_transform.affine_inverse() * p
	var q := Vector3(clampf(l.x, -hs.x, hs.x), clampf(l.y, 0.0, hs.y * 2.0), clampf(l.z, -hs.z, hs.z))
	return (o.global_transform * q).distance_to(p)


## The gap between two vehicles' bodies (0 when touching), boxes seen from above.
static func gap_between(a: Vehicle, b: Vehicle) -> float:
	var ca := a.global_position
	var to := b.global_position - ca
	to.y = 0.0
	var d := to.length()
	if d < 0.01:
		return 0.0
	var dir := to / d
	var ha: Vector3 = a.get_meta("half_size", Vector3(0.9, 0.9, 2.4))
	# how far a's box reaches towards b
	var reach := absf(dir.dot(a.global_basis.x)) * ha.x + absf(dir.dot(a.global_basis.z)) * ha.z
	var p := ca + dir * minf(reach, d)
	return maxf(0.0, box_distance(b, Vector3(p.x, b.global_position.y + 0.5, p.z)))


func _wreck_tick(dt: float) -> void:
	_wreck_t += dt
	if _light:
		_light.light_energy = maxf(0.0, (3.0 + sin(_wreck_t * 21.0) * 0.6) * clampf((WRECK_FIRE - _wreck_t) / 3.0, 0.0, 1.0))
	if _wreck_t > WRECK_FIRE and not _flames.is_empty():
		for f in _flames:
			f.emitting = false
		_flames.clear()
	if _smoke and _wreck_t > WRECK_SMOKE:
		_smoke.emitting = false


func _clear_flames() -> void:
	for f in _flames:
		if is_instance_valid(f):
			f.queue_free()
	_flames.clear()
	if _light:
		_light.queue_free()
		_light = null


## The burnt-out shell: everything soot black and dull, the glass gone, no badge.
static var _charred: StandardMaterial3D
func _char() -> void:
	if _charred == null:
		_charred = StandardMaterial3D.new()
		_charred.albedo_color = Color(0.075, 0.07, 0.065)
		_charred.roughness = 1.0
	var visual := v.get_node_or_null("Visual")
	if visual == null:
		return
	for n in visual.find_children("*", "", true, false):
		if n is MeshInstance3D:
			var m := n as MeshInstance3D
			if m.mesh is TextMesh:
				m.visible = false
				continue
			var glass := false
			if m.mesh:
				for s in m.mesh.get_surface_count():
					var mat := m.mesh.surface_get_material(s)
					if mat and mat.resource_name == "veh_glass":
						glass = true
			if glass and m.mesh.get_surface_count() == 1:
				m.visible = false
				continue
			for s in (m.mesh.get_surface_count() if m.mesh else 0):
				var mat := m.mesh.surface_get_material(s)
				if mat and mat.resource_name == "veh_glass":
					var clear := StandardMaterial3D.new()
					clear.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
					clear.albedo_color = Color(0, 0, 0, 0)
					m.set_surface_override_material(s, clear)
				else:
					m.set_surface_override_material(s, _charred)
