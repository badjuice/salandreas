class_name Vehicle
extends RigidBody3D
## A drivable vehicle (GTA-arcade handling) built by VehicleModel and baked to
## scenes/vehicles/<id>.scn. Raycast wheels instead of VehicleBody3D, for control:
##   suspension: spring + damper per wheel ray, anti-roll per axle
##   tyres: longitudinal and lateral forces limited by a friction circle (grip x load);
##     less grip and extra drag off the paved roads, per model (VehicleCatalog)
##   engine force fading out towards top speed, brakes, reverse once stopped, handbrake
##     (rear wheels lock and lose side grip: slides), steering that narrows with speed
##   a little control in the air (pitch with W/S, roll with A/D), downforce
##   bike and quad: kept upright by a roll stabiliser; the bike leans into turns visually
##   water: the engine dies for good once water covers the EnginePoint (GTA), lights go out,
##     the vehicle floats a moment and slowly sinks
## Parked vehicles hold the handbrake; far from the player they freeze (no physics cost).

signal engine_died

const DOOR_ANGLE := deg_to_rad(70.0)
const RAY_MASK := 1 | 4 | 8
const FREEZE_FAR := 150.0
const UNFREEZE_NEAR := 130.0
const RAY_LIFT := 0.6
## Handlebar grip ends in the vehicle's local space (VehicleModel: P(u, v, x) = (x, v, -u)).
const GRIPS := {
	"brutus_monstro": [Vector3(-0.37, 1.26, -0.4), Vector3(0.37, 1.26, -0.4)],
	"ventania_450": [Vector3(-0.34, 1.2, -0.54), Vector3(0.34, 1.2, -0.54)],
}
const ROLL_DECEL := 0.9        # m/s², tyres and bearings
const ENGINE_BRAKE := 1.6      # m/s², off the throttle in gear
const HOLD_SPEED := 1.2
const HOLD_GRIP := 0.38        # holds on slopes up to ~20°

## LocationInfo of the world (paved roads vs. sand and rock), set by main.
static var info: LocationInfo
## The node vehicles stay awake around (the player), set by main.
static var focus: Node3D

@export var model_id := ""
@export var paint := Color.WHITE

var spec := {}
var throttle := 0.0          # -1..1 (S..W)
var steer_input := 0.0       # -1 left .. 1 right
var handbrake := true        # parked: on
var horn := false
var driver: Node3D
var engine_dead := false
var sea_level := 0.0
var submerged := 0.0         # 0..1 of the body under water
var door := 0.0              # 0 shut .. 1 open (driven by the player's enter/exit sequence)
var grounded_wheels := 0
var offroad := false         # most wheels on sand/rock
var braking := false
var reversing := false
var rpm := 0.0               # 0..1 (sound, HUD)

var _wheels: Array[Dictionary] = []
var _steer := 0.0
var _visual: Node3D
var _seat: Marker3D
var _door: Node3D
var _slide: Node3D
var _slide_rest := Vector3.ZERO
var _tail_mat: StandardMaterial3D
var _head_mat: StandardMaterial3D
var _sound: VehicleSound
var _freeze_check := 0.0
var _lean := 0.0
var _float_pts: Array[Vector3] = []


func _ready() -> void:
	spec = VehicleCatalog.spec(model_id)
	_visual = $Visual
	_seat = $Visual/Seat
	_door = get_node_or_null("Visual/DoorL")
	_slide = get_node_or_null("Visual/DoorSlide")
	if _slide:
		_slide_rest = _slide.position
	can_sleep = true
	freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	var kind := String(spec.kind)
	for w: Node3D in $Visual/Wheels.get_children():
		var front: bool = w.get_meta("front", false)
		var four := kind in ["pickup", "wagon", "quad"]
		_wheels.append({
			"node": w, "steer": w.get_node("Steer"), "spin": w.get_node("Steer/Spin"),
			"rest": w.position, "front": front, "driven": four or not front,
			"comp": float(spec.travel), "spin_a": 0.0, "grounded": false, "pair": -1,
		})
	# anti-roll pairs (left/right on the same axle)
	for i in _wheels.size():
		for j in _wheels.size():
			if i != j and _wheels[i].front == _wheels[j].front and (_wheels[i].rest as Vector3).x < (_wheels[j].rest as Vector3).x:
				_wheels[i].pair = j
	var hs: Vector3 = get_meta("half_size", Vector3(0.9, 0.9, 2.4))
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			for y: float in [0.35, hs.y * 1.6]:
				_float_pts.append(Vector3(sx * hs.x * 0.85, y, sz * hs.z * 0.85))
	# a little heavier than real (GTA cars feel planted) and slippery bodywork, so scraping
	# a bump or a rock slides instead of stopping the car dead
	gravity_scale = 1.35
	continuous_cd = true
	var pm := PhysicsMaterial.new()
	pm.friction = 0.15
	pm.bounce = 0.05
	physics_material_override = pm
	# bump stops: a sphere inside each wheel, only touches the ground when the suspension is
	# bottomed out (hard landings: the wheels never sink through the ground)
	for w in _wheels:
		var cs := CollisionShape3D.new()
		var sp := SphereShape3D.new()
		sp.radius = float(spec.radius) * 0.75
		cs.shape = sp
		cs.position = (w.rest as Vector3) + Vector3.UP * float(spec.travel) * 0.9
		cs.name = "BumpStop"
		add_child(cs)
	_instance_materials()
	_sound = VehicleSound.new()
	_sound.name = "Sound"
	add_child(_sound)


## Per-vehicle copies of the paint and light materials (colour, brake lights, dead engine).
func _instance_materials() -> void:
	var copies := {}
	for mi in _visual.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null or m.mesh is TextMesh:
			continue
		for s in m.mesh.get_surface_count():
			var mat := m.mesh.surface_get_material(s) as StandardMaterial3D
			if mat == null or mat.resource_name not in ["veh_paint", "veh_tail", "veh_head"]:
				continue
			if not copies.has(mat.resource_name):
				var c := mat.duplicate() as StandardMaterial3D
				if mat.resource_name == "veh_paint":
					c.albedo_color = paint
				copies[mat.resource_name] = c
			m.set_surface_override_material(s, copies[mat.resource_name])
	_tail_mat = copies.get("veh_tail")
	_head_mat = copies.get("veh_head")


func title() -> String:
	return VehicleCatalog.title(model_id)


func has_doors() -> bool:
	return VehicleCatalog.has_doors(model_id)


func is_bike() -> bool:
	return String(spec.get("kind", "")) == "bike"


func speed() -> float:
	return linear_velocity.length()


func forward_speed() -> float:
	return linear_velocity.dot(-global_basis.z)


func seat() -> Marker3D:
	return _seat


func door_spot() -> Transform3D:
	return ($DoorSpot as Marker3D).global_transform


## Where the driver's head is under water (O2 drains inside a sunk car).
func head_underwater() -> bool:
	return _seat.global_position.y + 0.62 < sea_level


func engine_running() -> bool:
	return driver != null and not engine_dead


## Handlebar grips [left, right] in world space (quad and bike; follows the bike's lean).
func grips() -> Array:
	var g: Array = GRIPS.get(model_id, [])
	return g.map(func(p: Vector3) -> Vector3: return _visual.global_transform * p)


func set_door(t: float) -> void:
	door = clampf(t, 0.0, 1.0)
	if _door:
		_door.rotation.y = -DOOR_ANGLE * door
	if _slide:
		# out a little, then back along the rail
		_slide.position = _slide_rest + Vector3(0.1 * minf(door * 4.0, 1.0), 0, 1.0 * door)


func set_driver(d: Node3D) -> void:
	driver = d
	if d:
		freeze = false
		sleeping = false
		handbrake = false
	else:
		throttle = 0.0
		steer_input = 0.0
		horn = false


# ------------------------------------------------------------------ physics --

func _physics_process(dt: float) -> void:
	_freeze_check -= dt
	if _freeze_check <= 0.0:
		_freeze_check = 0.5
		_update_freeze()
	if freeze:
		return
	_water(dt)
	if sleeping and driver == null:
		return
	var b := global_basis
	var up := b.y
	var fwd := -b.z
	var com := global_transform * center_of_mass
	var spd := linear_velocity.dot(fwd)
	var top: float = spec.top
	var running := engine_running()
	var thr := throttle if running else 0.0
	var steer_max := deg_to_rad(float(spec.steer)) * (1.0 - 0.6 * clampf(absf(spd) / top, 0.0, 1.0))
	_steer = move_toward(_steer, -steer_input * steer_max, dt * 2.8)
	braking = (thr > 0.1 and spd < -0.8) or (thr < -0.1 and spd > 0.8)
	reversing = thr < -0.1 and spd <= 0.8
	var hb := handbrake
	var space := get_world_3d().direct_space_state
	var travel: float = spec.travel
	var r: float = spec.radius
	var n := _wheels.size()
	var m_w := mass / n
	var k := mass * 9.8 / (n * travel)
	var c := 2.0 * 0.42 * sqrt(k * m_w)
	var driven := 0
	for w in _wheels:
		if w.driven:
			driven += 1
	grounded_wheels = 0
	var off := 0
	var loads := []
	loads.resize(n)
	for i in n:
		var w := _wheels[i]
		var rest: Vector3 = w.rest
		var mount := global_transform * (rest + Vector3.UP * travel)
		var ray_len := travel * 2.0 + r
		# cast from higher up so a wheel pushed into the ground on a hard landing still finds it
		var q := PhysicsRayQueryParameters3D.create(mount + up * RAY_LIFT, mount - up * ray_len, RAY_MASK, [get_rid()])
		var hit := space.intersect_ray(q)
		var prev: float = w.comp
		if hit.is_empty():
			w.comp = 0.0
			w.grounded = false
			loads[i] = 0.0
			_wheel_visual(w, dt, spd)
			continue
		var dist := (mount + up * RAY_LIFT).distance_to(hit.position) - RAY_LIFT
		var comp := clampf(ray_len - dist, 0.0, travel * 2.0)
		var sunk := maxf(0.0, -dist)      # contact above the mount: bottomed out hard
		w.comp = comp
		w.grounded = true
		grounded_wheels += 1
		var fz := maxf(0.0, k * comp + c * (comp - prev) / dt)
		if comp >= travel * 1.9:
			fz += k * 4.0 * (comp - travel * 1.9)        # bump stop
		fz += k * 8.0 * sunk
		loads[i] = fz
		var contact: Vector3 = hit.position
		apply_force(up * fz, contact - global_position)
		# tyre
		var nrm: Vector3 = hit.normal
		var wf := fwd.rotated(up, _steer) if w.front else fwd
		var f := (wf - nrm * wf.dot(nrm)).normalized()
		var right := f.cross(nrm)
		var pv := linear_velocity + angular_velocity.cross(contact - com)
		var vl := pv.dot(f)
		var vs := pv.dot(right)
		var is_off := _is_offroad(hit.collider, contact)
		if is_off:
			off += 1
		var mu: float = float(spec.grip) * (float(spec.offroad_grip) if is_off else 1.0)
		if submerged > 0.3:
			mu *= 0.5
		var rear_hb: bool = hb and not w.front
		var lat := -vs * m_w / dt * (0.12 if rear_hb else 0.6)
		var lon := 0.0
		if w.driven and absf(thr) > 0.05 and not braking:
			if thr > 0.0:
				var x := clampf(spd / top, 0.0, 1.0)
				lon += thr * float(spec.engine) / driven * clampf(1.0 - x * x * x, 0.0, 1.0)
			else:
				var rev := top * 0.3
				var x := clampf(-spd / rev, 0.0, 1.0)
				lon += thr * float(spec.engine) * 0.6 / driven * clampf(1.0 - x * x, 0.0, 1.0)
		var stop_f := -vl * m_w / dt
		var coasting := absf(thr) < 0.05
		if braking:
			var bf: float = float(spec.brake) / n * absf(thr)
			lon += clampf(stop_f, -bf, bf)
		elif rear_hb:
			lon += stop_f              # rear wheels locked: as hard as the tyres allow
		elif hb:
			# front wheels: some braking under the handbrake, all four held when parked
			lon += stop_f * (0.9 if driver == null else 0.45)
		elif not w.driven or coasting:
			# rolling resistance (a constant deceleration, so the car really stops) plus
			# engine braking off the throttle; off-road sand drags harder
			var decel := ROLL_DECEL + (ENGINE_BRAKE if running and w.driven else 0.0)
			if is_off:
				decel += float(spec.offroad_drag) * 6.0
			var cap := m_w * decel
			lon += clampf(stop_f, -cap, cap)
			# nearly stopped: brakes and gearbox hold it on a slope (a gentle hill does not
			# roll a parked car away; a steep one still does)
			if coasting and absf(vl) < HOLD_SPEED:
				var hold := m_w * 9.8 * gravity_scale * HOLD_GRIP
				lon += clampf(stop_f, -hold, hold)
		elif is_off:
			lon += -vl * m_w * float(spec.offroad_drag)
		var lim := mu * fz
		var fv := Vector2(lon, lat)
		if fv.length() > lim:
			fv = fv.normalized() * lim
		# forces at a point raised toward the centre of mass (less body roll, no tipping on curbs)
		var at := contact + up * (up.dot(com - contact) * 0.65)
		apply_force(f * fv.x + right * fv.y, at - global_position)
		_wheel_visual(w, dt, vl)
	# anti-roll bars
	for i in n:
		var j: int = _wheels[i].pair
		if j < 0 or not _wheels[i].grounded or not _wheels[j].grounded:
			continue
		var diff: float = _wheels[i].comp - _wheels[j].comp
		var ar := diff * k * 0.6
		apply_force(up * ar, global_transform * (_wheels[i].rest as Vector3) - global_position)
		apply_force(-up * ar, global_transform * (_wheels[j].rest as Vector3) - global_position)
	offroad = off * 2 > grounded_wheels and grounded_wheels > 0
	# downforce, air control, stabilisers
	apply_central_force(-linear_velocity * linear_velocity.length() * mass * 0.00035)    # air drag
	if grounded_wheels > 0:
		apply_central_force(-up * spd * spd * mass * 0.0015)
	elif driver != null:
		apply_torque(b.x * (-throttle * mass * 0.9) + fwd * (steer_input * mass * 0.9))
	var kind := String(spec.kind)
	if kind in ["bike", "quad"] and up.y > 0.2:
		var kp := mass * (24.0 if kind == "bike" else 6.0)
		var kd := mass * (4.0 if kind == "bike" else 1.5)
		var roll := b.x.y
		apply_torque(fwd * (roll * kp - angular_velocity.dot(fwd) * kd))
	if kind == "bike":
		var want := clampf(-_steer / deg_to_rad(float(spec.steer)) * clampf(absf(spd) / 12.0, 0.0, 1.0), -1.0, 1.0) * 0.55
		_lean = lerpf(_lean, want, 1.0 - exp(-5.0 * dt))
		_visual.rotation.z = _lean
	rpm = _rpm(absf(spd), top, thr)
	_update_lights()


func _wheel_visual(w: Dictionary, dt: float, vl: float) -> void:
	var node: Node3D = w.node
	node.position = (w.rest as Vector3) + Vector3.UP * (float(w.comp) - float(spec.travel))
	(w.steer as Node3D).rotation.y = _steer if w.front else 0.0
	var a: float = w.spin_a - vl / float(spec.radius) * dt
	w.spin_a = wrapf(a, -PI, PI)
	(w.spin as Node3D).rotation.x = w.spin_a


func _is_offroad(collider: Object, p: Vector3) -> bool:
	if collider == null or not (collider is Node) or (collider as Node).name != "TerrainCollision":
		return false        # bridges, quays, decks, boulders: hard ground
	return info == null or not info.paved(Vector2(p.x, p.z))


func _water(_dt: float) -> void:
	var t := global_transform
	var under := 0
	for p in _float_pts:
		var wp := t * p
		var depth := sea_level - wp.y
		if depth <= 0.0:
			continue
		under += 1
		var share := mass * 9.8 * 0.85 / _float_pts.size()
		apply_force(Vector3.UP * share * clampf(depth / 0.6, 0.0, 1.0), wp - global_position)
	submerged = float(under) / _float_pts.size()
	if under > 0:
		apply_central_force(-linear_velocity * mass * 1.4 * submerged)
		apply_torque(-angular_velocity * mass * 1.2 * submerged)
	if not engine_dead and ($EnginePoint as Marker3D).global_position.y < sea_level - 0.05:
		engine_dead = true
		throttle = 0.0
		engine_died.emit()


func _rpm(spd: float, top: float, thr: float) -> float:
	if not engine_running():
		return 0.0
	var gears := 5
	var x := clampf(spd / top, 0.0, 0.999) * gears
	var in_gear := x - floorf(x)
	var base := 0.18 + 0.12 * floorf(x) / gears
	return clampf(base + in_gear * 0.75 * (0.6 + 0.4 * absf(thr)), 0.12, 1.0)


func _update_lights() -> void:
	if _tail_mat:
		var e := 0.0
		if engine_running():
			e = 2.6 if (braking or handbrake) else 0.5
		_tail_mat.emission_energy_multiplier = e
	if _head_mat:
		_head_mat.emission_energy_multiplier = 0.0 if engine_dead else (1.2 if engine_running() else 0.25)


func _update_freeze() -> void:
	if focus == null or driver != null:
		if freeze:
			freeze = false
		return
	var d := global_position.distance_to(focus.global_position)
	if not freeze and d > FREEZE_FAR and linear_velocity.length() < 0.3:
		freeze = true
	elif freeze and d < UNFREEZE_NEAR:
		freeze = false


func _process(_delta: float) -> void:
	if _sound:
		_sound.running = engine_running()
		_sound.rpm = rpm
		_sound.load = absf(throttle) if engine_running() else 0.0
		_sound.horn = horn and driver != null
