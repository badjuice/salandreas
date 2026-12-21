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
##   nothing keeps a car on its wheels: a hard turn at speed, a kerb, a ramp or a blast can
##   roll it; the player pushes it back over (F next to it, flip_upright)
##   bike: balanced by a roll stabiliser while ridden (or parked upright), leans into turns
##   water: the engine dies for good once water covers the EnginePoint (GTA), lights go out,
##     the vehicle floats a moment and slowly sinks
## Parked vehicles hold the handbrake; far from the player they freeze (no physics cost).

signal engine_died

const DOOR_ANGLE := deg_to_rad(70.0)
const SCISSOR_ANGLE := deg_to_rad(75.0)
const RAY_MASK := 1 | 4 | 8
const FREEZE_FAR := 150.0
const UNFREEZE_NEAR := 130.0
const RAY_LIFT := 0.6
const TREAD_SAMPLES := [0.0, 0.35, 0.6, 0.8, 0.92, 1.3, 1.8]   # where along the tyre (x radius, ahead of the axle) the ground is felt
const MAX_COMP_RATE := 2.0                           # m/s the damper is allowed to see
const PROGRESSIVE_FROM := 1.25  # x travel: the spring stiffens past this compression...
const PROGRESSIVE := 6.0        # ...by k * this * excess² / travel
const KERB_MIN := 0.04          # m: a step up ahead of a tyre higher than this is climbed...
const KERB_MAX := 0.45          # ...up to this (taller is a wall)
const KERB_VMAX := 4.5          # m/s the most upward speed a kerb gives a corner
const KERB_ASSIST := 0.5        # share of the missing upward speed given each physics frame
const KERB_COST := 0.35         # forward speed given up per m/s of lift
const PEOPLE_MASK := 2 | 32    # player, pedestrians: run over (they don't push the car)
const HIT_SPEED := 4.0         # m/s: slower than this a person just gets nudged
## Handlebar grip ends in the vehicle's local space (VehicleModel: P(u, v, x) = (x, v, -u)).
const GRIPS := {
	"brutus_monstro": [Vector3(-0.37, 1.26, -0.4), Vector3(0.37, 1.26, -0.4)],
	"ventania_450": [Vector3(-0.34, 1.2, -0.54), Vector3(0.34, 1.2, -0.54)],
}
const ROLL_DECEL := 0.9        # m/s², tyres and bearings
const ENGINE_BRAKE := 2.4      # m/s², off the throttle in gear
const EMPTY_DRAG := 2.4        # m/s², nobody in it (bailed out): stalled in gear, slows like a car off the throttle
## Response on top of the spec numbers (snappier pick-up and braking; top speeds unchanged).
## Yaw assist (GTA-arcade): the body is turned towards the yaw rate the front wheels ask for
## (within what the tyres can hold), so it turns in sharply and catches a slide by itself;
## off under the handbrake (drifts) and in the air. x handling, 1/s.
const YAW_ASSIST := 3.2
const ENGINE_GAIN := 1.4
const BRAKE_GAIN := 1.3
const STEER_IN := 5.4          # rad/s the wheels turn towards the input
const STEER_BACK := 8.5        # rad/s they straighten when it's let go (or reversed)
const HOLD_SPEED := 1.2
const HOLD_GRIP := 0.38        # holds on slopes up to ~20°

## LocationInfo of the world (paved roads vs. sand and rock), set by main.
static var info: LocationInfo
## The node vehicles stay awake around (the player), set by main.
static var focus: Node3D

@export var model_id := ""
@export var paint := Color.WHITE

var spec := {}
const LOW_GEAR := 1.7         # engine pull at a standstill on the road (x engine), easing to 1x by...
const LOW_GEAR_SPEED := 2.8   # ...this speed (m/s, ~10 km/h)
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
var _door_r: Node3D
var door_r := 0.0            # passenger door (or the HiAce's sliding door)
var ai: Node                 # TrafficDriver when an NPC drives
var _slide: Node3D
var _slide_rest := Vector3.ZERO
var _tail_mat: StandardMaterial3D
var _head_mat: StandardMaterial3D
var _sound: VehicleSound
var _freeze_check := 0.0
var _lean := 0.0
var _float_pts: Array[Vector3] = []
var damage: VehicleDamage      # health, smoke, fire, the explosion
const FLIP_TIME := 1.6
var _flip_t := 0.0
var _flip_away := Vector3.RIGHT


func _ready() -> void:
	spec = VehicleCatalog.spec(model_id)
	_visual = $Visual
	_seat = $Visual/Seat
	_door = get_node_or_null("Visual/DoorL")
	_door_r = get_node_or_null("Visual/DoorR")
	_slide = get_node_or_null("Visual/DoorSlide")
	if _slide:
		_slide_rest = _slide.position
	can_sleep = true
	freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	var kind := String(spec.kind)
	for w: Node3D in $Visual/Wheels.get_children():
		var front: bool = w.get_meta("front", false)
		var four: bool = kind in ["pickup", "wagon", "quad"] or bool(spec.get("awd", false))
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
		# (a bike's are smaller and higher: leaned into a turn, big ones would drag on the road)
		sp.radius = float(spec.radius) * (0.55 if is_bike() else 0.75)
		cs.shape = sp
		cs.position = (w.rest as Vector3) + Vector3.UP * float(spec.travel) * (1.2 if is_bike() else 0.9)
		cs.name = "BumpStop"
		cs.set_meta("bump_stop", true)
		add_child(cs)
	_instance_materials()
	_sound = VehicleSound.new()
	_sound.name = "Sound"
	add_child(_sound)
	_setup_fx()
	contact_monitor = true
	max_contacts_reported = 4
	damage = VehicleDamage.new()
	add_child(damage)
	damage.setup(self)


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


## Shot, blown up, burnt (Gunplay, Explosion, FirePatch): the vehicle's health.
func take_hit(amount: float, by: Node3D = null, kind := "bullet") -> void:
	if damage:
		damage.hurt(amount, by, kind)


func is_wrecked() -> bool:
	return damage != null and damage.wrecked


func on_fire() -> bool:
	return damage != null and damage.burning


## On its side or roof and (nearly) stopped: the player can push it back over.
func is_overturned() -> bool:
	return global_basis.y.y < 0.5 and linear_velocity.length() < 2.0 and driver == null and not is_wrecked() and _flip_t <= 0.0


## The interactable side (Player._scan_overturned): the prompt and F.
func prompt() -> String:
	return "Press F to flip the %s back over" % title()


func use(p: Node3D) -> bool:
	if not is_overturned():
		return false
	var away := global_position - p.global_position
	away.y = 0.0
	_flip_away = away.normalized() if away.length() > 0.01 else global_basis.x
	_flip_t = FLIP_TIME
	freeze = false
	sleeping = false
	if p.has_method("start_push"):
		p.call("start_push", self)
	return true


## Pushed over (GTA-style help, not a simulation of a person's strength): lifted a little and
## turned about the axis that brings its roof up, rolling away from whoever pushes.
func _flip_assist(dt: float) -> void:
	_flip_t -= dt
	var up := global_basis.y
	var axis := up.cross(Vector3.UP)
	if axis.length() < 0.25:
		# on its roof: roll it sideways, away from the player
		axis = Vector3.UP.cross(_flip_away)
	axis = axis.normalized()
	var ang := acos(clampf(up.y, -1.0, 1.0))
	var inertia := mass * 0.9
	apply_torque(axis * (ang * inertia * 7.0) - angular_velocity * inertia * 3.2)
	if up.y < 0.6:
		apply_central_force(Vector3.UP * mass * 9.8 * 0.55)
	if up.y > 0.93 and _flip_t < FLIP_TIME - 0.4:
		_flip_t = 0.0
		angular_velocity *= 0.3


## Engine power left: a badly hurt engine (black smoke) pulls less.
func power() -> float:
	if damage == null:
		return 1.0
	return 0.7 if damage.fraction() < VehicleDamage.SMOKE_BLACK else 1.0


## How quickly it answers the wheel: the spec's handling, or off_handling off the road.
func handling() -> float:
	return float(spec.get("off_handling" if offroad else "handling", 1.0))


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


## Where to stand to open a door: side 0 driver (left), 1 passenger (right).
func door_spot(side := 0) -> Transform3D:
	var mk := get_node_or_null("DoorSpotR" if side == 1 else "DoorSpot") as Marker3D
	if mk == null:
		mk = $DoorSpot
	return mk.global_transform


## Can be got into from the passenger side (cars: a right door or the HiAce's sliding door).
func has_passenger_door() -> bool:
	return has_doors() and (_door_r != null or _slide != null) and has_node("DoorSpotR")


## Passenger seat in the driver seat's local space (the seat mirrored across the car).
func passenger_offset() -> Vector3:
	return Vector3(-2.0 * _seat.position.x, 0, 0)


func is_npc_driven() -> bool:
	return ai != null and is_instance_valid(ai) and driver != null and driver == ai.get("body")


## Where the driver's head is under water (O2 drains inside a sunk car).
func head_underwater() -> bool:
	return _seat.global_position.y + 0.62 < sea_level


func engine_running() -> bool:
	return driver != null and not engine_dead


## Handlebar grips [left, right] in world space (quad and bike; follows the bike's lean).
func grips() -> Array:
	var g: Array = GRIPS.get(model_id, [])
	return g.map(func(p: Vector3) -> Vector3: return _visual.global_transform * p)


func set_door(t: float, side := 0) -> void:
	if side == 1:
		door_r = clampf(t, 0.0, 1.0)
		if _door_r:
			if spec.get("scissor", false):
				_door_r.rotation = Vector3(-SCISSOR_ANGLE * door_r, 0.12 * door_r, 0.0)
			else:
				_door_r.rotation.y = DOOR_ANGLE * door_r
		if _slide:
			# out a little, then back along the rail
			_slide.position = _slide_rest + Vector3(0.1 * minf(door_r * 4.0, 1.0), 0, 1.0 * door_r)
		return
	door = clampf(t, 0.0, 1.0)
	if _door:
		if spec.get("scissor", false):
			_door.rotation = Vector3(-SCISSOR_ANGLE * door, -0.12 * door, 0.0)    # up, a touch out
		else:
			_door.rotation.y = -DOOR_ANGLE * door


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
	if _flip_t > 0.0:
		_flip_assist(dt)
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
	# the wheel turns less at speed (over an ordinary car's top speed, a supercar's even less)
	var steer_max := deg_to_rad(float(spec.steer)) * (1.0 - 0.5 * clampf(absf(spd) / minf(top, 45.0), 0.0, 1.0)) \
		* minf(1.0, 45.0 / maxf(absf(spd), 1.0))
	var want_steer := -steer_input * steer_max
	var back := absf(want_steer) < absf(_steer) or want_steer * _steer < 0.0
	var hd := handling()
	_steer = move_toward(_steer, want_steer, dt * (STEER_BACK if back else STEER_IN) * hd)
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
	# part-time 4x4 (spec "awd_off"): the front axle joins in off the paved road
	var awd: bool = spec.get("awd_off", false) and offroad
	var driven := 0
	for w in _wheels:
		if w.driven or awd:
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
		# the tyre is round: besides the ray under its centre, rays along the front of the tread
		# (the way it is rolling) feel a kerb or a rock before the axle gets there, and the wheel
		# rides up onto it instead of the car hitting the step. Each ray counts by how far the
		# tyre's circle is above the ground at that point: the highest one carries the wheel.
		var wf0 := fwd.rotated(up, _steer) if w.front else fwd
		var roll := 1.0 if spd >= -0.3 else -1.0
		var hit := {}
		var best := -INF
		var d_under := INF          # ground under the axle (raw ray distance from the mount)
		var step_up := 0.0          # the highest ground ahead above that...
		var step_at := 1.0          # ...and how far ahead (x radius)
		for dx: float in TREAD_SAMPLES:
			if dx > 1.0 and absf(spd) < 6.0:
				continue            # the look-ahead rays only matter at speed
			var o := wf0 * dx * r * roll
			var q := PhysicsRayQueryParameters3D.create(mount + o + up * RAY_LIFT, mount + o - up * ray_len, RAY_MASK, [get_rid()])
			var h := space.intersect_ray(q)
			# ground facing away from the car's own up (on its side, on its roof, a wall) is not
			# under the tyre
			if h.is_empty() or (h.normal as Vector3).dot(up) < 0.35:
				continue
			var lift := r - sqrt(maxf(0.0, r * r - minf(dx, 1.0) * r * minf(dx, 1.0) * r))      # tyre circle above its bottom here
			var d_raw := (mount + o + up * RAY_LIFT).distance_to(h.position) - RAY_LIFT
			if dx == 0.0:
				d_under = d_raw
			elif d_under < INF and d_under - d_raw > step_up:
				step_up = d_under - d_raw
				step_at = dx
			if dx > 1.0:
				continue            # look-ahead only: warns of a kerb, carries no load
			var d_eff := d_raw + lift
			if ray_len - d_eff > best:
				best = ray_len - d_eff
				hit = h
				hit["d_eff"] = d_eff
		var prev: float = w.comp
		if hit.is_empty() or best <= 0.0:
			w.comp = 0.0
			w.grounded = false
			w.slip = 0.0
			loads[i] = 0.0
			_wheel_visual(w, dt, spd)
			continue
		var dist: float = hit.d_eff
		var comp := clampf(ray_len - dist, 0.0, travel * 2.0)
		var sunk := maxf(0.0, -dist)      # contact above the mount: bottomed out hard
		# a kerb face makes the compression jump in one step: the damper sees a capped rate
		# (a real tyre squashes over it) so the hop is a firm push, not a kick into the air
		prev = maxf(prev, comp - MAX_COMP_RATE * dt)
		# kerb climbing: a step up ahead of the tyre (not a wall) pushes the wheel up the way a
		# kerb edge does on a round tyre, so that corner is on top by the time the axle gets
		# there, for a little forward speed
		if step_up > KERB_MIN and step_up < KERB_MAX and roll * spd > 0.4 and up.y > 0.7:
			var reach := maxf(float(step_at) * r * 0.85, 0.06) / absf(spd)
			var v_need := minf((step_up - maxf(0.0, travel * 2.0 - comp) * 0.5) / reach, KERB_VMAX)
			# pushed in halfway to the axle's middle: it pitches the car up the kerb more than
			# it rolls it (a narrow quad hitting a kerb at a slant would tip over)
			var loc := global_basis.inverse() * (mount - global_position)
			loc.x *= 0.5
			var arm := global_basis * loc
			var v_now := (linear_velocity + angular_velocity.cross(mount - com)).dot(up)
			if v_need > v_now:
				var dv := (v_need - v_now) * KERB_ASSIST
				apply_impulse(up * dv * m_w, arm)
				apply_impulse(-fwd * roll * dv * m_w * KERB_COST, arm)
		w.comp = comp
		w.grounded = true
		grounded_wheels += 1
		var fz := maxf(0.0, k * comp + c * (comp - prev) / dt)
		# progressive in the last part of the travel (bump rubber): an axle carrying twice its
		# share (braking, a steep street, a kerb) still keeps travel in hand instead of
		# bottoming out and dragging the bodywork
		if comp > travel * PROGRESSIVE_FROM:
			var e := comp - travel * PROGRESSIVE_FROM
			fz += k * PROGRESSIVE * e * e / travel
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
		var parked := driver == null and hb
		# how hard the tyre fights a sideways slide: handling on the road and off it
		var bite := 0.75 * clampf(float(spec.get("off_handling" if is_off else "handling", 1.0)), 0.5, 1.8)
		var lat := -vs * m_w / dt * (bite if (parked or not rear_hb) else 0.12)
		# standing still, tyres hold against the slope (static friction): without this a car
		# parked across a hill creeps sideways, and a parked one rolls along it
		var g := Vector3.DOWN * 9.8 * gravity_scale * m_w
		if absf(vs) < HOLD_SPEED:
			lat -= g.dot(right)
		var lon := 0.0
		var drives: bool = w.driven or awd
		if drives and absf(thr) > 0.05 and not braking:
			if thr > 0.0:
				var top_w := top
				var fe := float(spec.engine) * ENGINE_GAIN * power() / driven
				if is_off:
					# off the road: a realistic top speed, low-range pull at a crawl, and a power
					# limit (force falls with speed, so a steep climb is slow going)
					var ot := float(spec.get("off_top", top * 3.6)) / 3.6
					top_w = minf(top, ot)
					fe *= lerpf(float(spec.get("crawl", 1.0)), 1.0, clampf(absf(spd) / (ot * 0.35), 0.0, 1.0))
					fe = minf(fe, float(spec.get("off_kw", 1e6)) * 1000.0 * power() / driven / maxf(absf(spd), 1.5))
				else:
					# first gear: more pull at walking pace (creeping up a kerb, pulling away uphill)
					fe *= lerpf(LOW_GEAR, 1.0, clampf(absf(spd) / LOW_GEAR_SPEED, 0.0, 1.0))
				var x := clampf(spd / top_w, 0.0, 1.0)
				lon += thr * fe * clampf(1.0 - x * x * x, 0.0, 1.0)
			else:
				var rev := top * 0.3
				var x := clampf(-spd / rev, 0.0, 1.0)
				lon += thr * float(spec.engine) * ENGINE_GAIN * 0.6 * power() / driven * clampf(1.0 - x * x, 0.0, 1.0)
		var stop_f := -vl * m_w / dt
		var coasting := absf(thr) < 0.05
		if braking:
			var bf: float = float(spec.brake) * BRAKE_GAIN / n * absf(thr)
			lon += clampf(stop_f, -bf, bf)
		elif rear_hb:
			lon += stop_f              # rear wheels locked: as hard as the tyres allow
			if parked and absf(vl) < HOLD_SPEED:
				lon -= g.dot(f)
		elif hb:
			# front wheels: some braking under the handbrake, all four held when parked
			lon += stop_f * (0.9 if driver == null else 0.45)
			if parked and absf(vl) < HOLD_SPEED:
				lon -= g.dot(f)
		elif not drives or coasting:
			# rolling resistance (a constant deceleration, so the car really stops) plus
			# engine braking off the throttle; off-road sand drags harder
			var decel := ROLL_DECEL + (ENGINE_BRAKE if running and drives else 0.0)
			if driver == null:
				decel += EMPTY_DRAG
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
		# tyre smoke: sliding sideways, spinning up from a standstill, or locked under braking
		var spin_up: bool = drives and thr > 0.8 and spd < 7.0 and spd > -0.5
		var locked: bool = (braking and absf(thr) > 0.8 or rear_hb) and absf(vl) > 4.0
		w.slip = clampf(maxf(absf(vs) - 2.5, 0.0) / 4.0 + (0.8 if spin_up else 0.0) + (0.7 if locked else 0.0), 0.0, 1.0)
		w.contact = contact
		w.dust = is_off
		var fv := Vector2(lon, lat)
		if fv.length() > lim:
			fv = fv.normalized() * lim
		# forces at a point raised a little toward the centre of mass (tames the body roll, but a
		# hard turn at speed can still tip it over: cars aren't protected from flipping)
		# (a bike leans into the turn and over the front under braking, so on one its tyre forces
		# pass through the centre of mass: they neither tip it over nor flip it over the bars)
		# On a narrow, tall one (the quad) the point goes up further, so that cornering at the
		# grip limit on flat ground alone can't roll it (track / 2 x height above the tyre is
		# the sideways g that tips it); bumps, kerbs and slopes still can.
		var hc := maxf(up.dot(com - contact), 0.05)
		var raise := 0.25
		if is_bike():
			raise = 0.9
		else:
			raise = clampf(1.0 - float(spec.track) / (2.0 * hc * mu * 1.1), 0.25, 0.8)
		var at := contact + up * (hc * raise)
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
	if driver != null and not hb and grounded_wheels * 2 >= n and up.y > 0.6:
		_yaw_assist(dt, spd, up, hd)
	# downforce, air control, stabilisers
	apply_central_force(-linear_velocity * linear_velocity.length() * mass * 0.00035 * float(spec.get("drag", 1.0)))    # air drag
	if grounded_wheels > 0:
		apply_central_force(-up * spd * spd * mass * 0.0005)
	elif driver != null:
		apply_torque(b.x * (-throttle * mass * 0.9) + fwd * (steer_input * mass * 0.9))
	var kind := String(spec.kind)
	if kind == "bike" and up.y > 0.2 and (driver != null or (up.y > 0.95 and spd < 1.0)):
		var kp := mass * 24.0
		var kd := mass * 4.0
		var roll := b.x.y
		apply_torque(fwd * (roll * kp - angular_velocity.dot(fwd) * kd))
		if driver == null and grounded_wheels > 0 and linear_velocity.length() < HOLD_SPEED:
			# on its stand: it stays put (the stabiliser alone let it drift a little)
			apply_central_force(-linear_velocity * mass * 8.0)
			apply_torque(-angular_velocity * mass * 2.0)
	if kind == "bike":
		var want := clampf(-_steer / deg_to_rad(float(spec.steer)) * clampf(absf(spd) / 12.0, 0.0, 1.0), -1.0, 1.0) * 0.55
		_lean = lerpf(_lean, want, 1.0 - exp(-5.0 * dt))
		_visual.rotation.z = _lean
	rpm = _rpm(absf(spd), top, thr)
	_update_lights()
	_update_fx()
	if linear_velocity.length() > HIT_SPEED * 0.6:
		_hit_people(space)


# ---------------------------------------------------------- people, effects --

var _hit_box: BoxShape3D
var _smoke: Array[CPUParticles3D] = []
var _sparks: CPUParticles3D
var _spark_t := 0.0
var spark_shape := -1      # the own collision shape that last threw sparks (probes)
var sparks_count := 0
var spark_at := Vector3.ZERO  # ...and where on the car (local)
var spark_with := ""          # ...and against what


## Anyone in the way of a moving vehicle gets hit (the car doesn't collide with people, so
## a box a little bigger than the body is checked each frame instead).
func _hit_people(space: PhysicsDirectSpaceState3D) -> void:
	if _hit_box == null:
		_hit_box = BoxShape3D.new()
		_hit_box.size = (get_meta("half_size", Vector3(0.9, 0.9, 2.4)) as Vector3) * 2.0 + Vector3(0.3, 0.0, 0.5)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _hit_box
	q.transform = Transform3D(global_basis, global_position + global_basis.y * _hit_box.size.y * 0.5)
	q.collision_mask = PEOPLE_MASK
	q.exclude = [get_rid()]
	for r in space.intersect_shape(q, 4):
		var who: Object = r.collider
		if who == driver or not who.has_method("hit_by_vehicle"):
			continue
		var now := Time.get_ticks_msec()
		if now - int((who as Node).get_meta("hit_at", 0)) < 900:
			continue
		var to: Vector3 = (who as Node3D).global_position - global_position
		var closing := linear_velocity.dot(to.normalized())
		if closing < 1.0:
			continue
		(who as Node).set_meta("hit_at", now)
		who.call("hit_by_vehicle", self, linear_velocity)
		if closing > HIT_SPEED:
			linear_velocity *= 0.93


func _setup_fx() -> void:
	var smoke_mat := StandardMaterial3D.new()
	smoke_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smoke_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smoke_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	smoke_mat.vertex_color_use_as_albedo = true
	# a soft round puff
	var puff := GradientTexture2D.new()
	puff.fill = GradientTexture2D.FILL_RADIAL
	puff.fill_from = Vector2(0.5, 0.5)
	puff.fill_to = Vector2(0.5, 0.0)
	puff.width = 64
	puff.height = 64
	var pg := Gradient.new()
	pg.set_color(0, Color(1, 1, 1, 1))
	pg.set_color(1, Color(1, 1, 1, 0))
	pg.add_point(0.5, Color(1, 1, 1, 0.55))
	puff.gradient = pg
	smoke_mat.albedo_texture = puff
	var quad := QuadMesh.new()
	quad.size = Vector2(0.9, 0.9)
	quad.material = smoke_mat
	var fade := Gradient.new()
	fade.set_color(0, Color(0.92, 0.9, 0.86, 0.5))
	fade.set_color(1, Color(0.85, 0.82, 0.78, 0.0))
	for w in _wheels:
		var p := CPUParticles3D.new()
		p.name = "Smoke%d" % _smoke.size()
		p.mesh = quad
		p.amount = 24
		p.lifetime = 1.4
		p.local_coords = false
		p.emitting = false
		p.direction = Vector3.UP
		p.spread = 50.0
		p.initial_velocity_min = 0.4
		p.initial_velocity_max = 1.2
		p.gravity = Vector3(0, 0.6, 0)
		p.damping_min = 1.0
		p.damping_max = 2.0
		p.scale_amount_min = 0.6
		p.scale_amount_max = 1.2
		var grow := Curve.new()
		grow.add_point(Vector2(0, 0.5))
		grow.add_point(Vector2(1, 2.6))
		p.scale_amount_curve = grow
		p.color_ramp = fade
		p.position = (w.rest as Vector3) + Vector3.DOWN * float(spec.radius) * 0.8
		add_child(p)
		_smoke.append(p)
		w.slip = 0.0
		w.contact = Vector3.ZERO
	# sparks when the body grinds along a wall or the ground
	_sparks = CPUParticles3D.new()
	_sparks.name = "Sparks"
	var spark_mat := StandardMaterial3D.new()
	spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	spark_mat.albedo_color = Color(1.0, 0.93, 0.55)
	spark_mat.disable_fog = true
	var bit := BoxMesh.new()
	bit.size = Vector3(0.035, 0.3, 0.035)     # streaks along their flight (align_y)
	bit.material = spark_mat
	_sparks.mesh = bit
	_sparks.amount = 70
	_sparks.lifetime = 0.45
	_sparks.local_coords = false
	_sparks.emitting = false
	_sparks.particle_flag_align_y = true
	_sparks.direction = Vector3.UP
	_sparks.spread = 70.0
	_sparks.initial_velocity_min = 2.5
	_sparks.initial_velocity_max = 6.0
	_sparks.gravity = Vector3(0, -9.8, 0)
	add_child(_sparks)


func _update_fx() -> void:
	for i in _wheels.size():
		var w := _wheels[i]
		var on: bool = w.grounded and float(w.get("slip", 0.0)) > 0.35 and submerged < 0.2
		if _smoke[i].emitting != on:
			_smoke[i].emitting = on
			# sand and dirt: dust instead of white tyre smoke
			_smoke[i].color = Color(0.86, 0.72, 0.52) if w.get("dust", false) else Color.WHITE
	_spark_t -= get_physics_process_delta_time()
	if _spark_t <= 0.0 and _sparks.emitting:
		_sparks.emitting = false


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if not contact_monitor or state.get_contact_count() == 0:
		return
	for i in state.get_contact_count():
		var other := state.get_contact_collider_object(i)
		if other == null or not (other is StaticBody3D or other is Vehicle) or (other as Node).has_meta("no_sparks"):
			continue
		# the bump stops are the tyres bottoming out: rubber, no sparks
		var own := shape_owner_get_owner(shape_find_owner(state.get_contact_local_shape(i))) as Node
		if own and own.has_meta("bump_stop"):
			continue
		var rel := state.get_contact_local_velocity_at_position(i) - state.get_contact_collider_velocity_at_position(i)
		var n := state.get_contact_local_normal(i)
		var slide := rel - n * rel.dot(n)
		if slide.length() > 4.0:
			_sparks.global_position = state.get_contact_collider_position(i)
			_sparks.direction = (n * 0.6 - slide.normalized() * 0.8).normalized()
			_sparks.emitting = true
			_spark_t = 0.25
			spark_shape = state.get_contact_local_shape(i)
			spark_at = global_transform.affine_inverse() * state.get_contact_local_position(i)
			spark_with = "%s/%s" % [(other as Node).get_parent().name, (other as Node).name]
			sparks_count += 1
			break


## Yaw towards what the steering asks for (speed x tan(wheel angle) / wheelbase), capped at the
## yaw rate the tyres can hold at this speed; fades in above a crawl.
func _yaw_assist(dt: float, spd: float, up: Vector3, hd: float) -> void:
	var ax: Array = spec.axles
	var wb := maxf(float(ax[0]) - float(ax[ax.size() - 1]), 0.8)
	var mu := float(spec.grip) * (float(spec.offroad_grip) if offroad else 1.0)
	var cap := mu * 9.8 * 1.1 / maxf(absf(spd), 3.0)
	var want := clampf(spd * tan(_steer) / wb, -cap, cap)
	var cur := angular_velocity.dot(up)
	var fade := clampf((absf(spd) - 2.0) / 4.0, 0.0, 1.0)
	var st := PhysicsServer3D.body_get_direct_state(get_rid())
	if st == null:
		return
	var iy := 1.0 / maxf(st.inverse_inertia.y, 1e-6)
	# don't add more than a frame's worth (no overshoot at a low tick rate)
	var gain := minf(YAW_ASSIST * hd, 0.5 / dt)
	apply_torque(up * (want - cur) * iy * gain * fade)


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
