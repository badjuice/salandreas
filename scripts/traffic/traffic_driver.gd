class_name TrafficDriver
extends Node
## Drives a traffic car along the road network (RoadGraph), keeping right (Cape Verde drives
## on the right), at a speed set by the road and its bends:
##   - looks ahead with three rays; slows down behind whatever is in the lane (the player,
##     another car, a pedestrian) and stops short of it, sounding the horn if it stays
##   - after waiting a couple of seconds behind something that doesn't move, pulls out into
##     the other lane to go round it if that lane looks clear, then back in; the longer it
##     waits the less it minds: it squeezes past with less room, then backs off and turns
##     round (or takes another road) rather than sit there (each driver has their patience)
##   - at the end of a road takes one of the roads that continue (mostly the straightest)
##   - stuck (hung on a curb, wedged against a wall, nosed into the sand) for a few seconds:
##     backs off with the wheel the other way, then heads for the nearest road and carries on
##   - every driver has their own pace (cruise): most near the limit, some slow, a few fast;
##     trucks and vans are slower
## The driver is a Pedestrian seated in the car (vehicle.driver); the player can pull them
## out (carjack). Without its driver, or upside down, the car is left alone.

const LOOK_RAYS := [-0.75, 0.0, 0.75]
const STUCK_AFTER := 2.5            # seconds not moving while wanting to
const REVERSE_FOR := 1.6
const SQUEEZE_AFTER := 4.0          # s past its patience: pulls out with only a short gap ahead
const GIVE_UP_AFTER := 9.0          # s past its patience: backs off and turns round
const GIVE_UP_REVERSE := 2.2
const MODEL_PACE := {"nakato_dynamo": 0.75, "nakato_aluguer": 0.9, "ferrarghini": 1.2}
const SPEEDS := {RoadGraph.Kind.MAJOR: 12.5, RoadGraph.Kind.RING: 15.0, RoadGraph.Kind.MINOR: 8.5,
	RoadGraph.Kind.UNKNOWN: 7.0, RoadGraph.Kind.PATH: 5.0}

var v: Vehicle
var body: Pedestrian
var graph: RoadGraph
var road := 0
var s := 0.0
var dir := 1
var lane := 1.6                      # metres right of the centre line
var cruise := 1.0                    # this driver's taste for speed
var halted := false                  # the player is coming for the car: stop and wait
var fire_exit := false               # the car is on fire: stop, get out and run (GTA)
var home: Node                       # where the driver goes when pulled out (TrafficManager)

var turning_round := 0.0             # > 0: U-turn at a dead end (seconds left)
var _dead_end := false
var _next: Array = []               # the road after this one, picked ~30 m before the end
var _wait := 0.0
var _pass := 0.0                     # > 0: overtaking (metres left to go in the other lane)
var _offset := 0.0                   # current lateral offset (eases between lanes)
var _honk := 0.0
var _rng := RandomNumberGenerator.new()
var _stuck_t := 0.0
var _reverse_t := 0.0
var _rev_steer := 0.0
var unstuck := 0                     # times it had to back off and find the road again
var patience := 2.5                  # s behind something before trying to get round it
var _blocked := 0.0                  # s held up behind something (decays when moving)
var _give_up := false                # backing off from a jam: turn round afterwards
var gave_up := 0                     # times it gave up on a jam and turned round


func setup(vehicle: Vehicle, driver: Pedestrian, g: RoadGraph, r: int, at_s: float, d: int, rng: RandomNumberGenerator) -> void:
	v = vehicle
	body = driver
	graph = g
	road = r
	s = at_s
	dir = d
	_rng.seed = rng.randi()
	cruise = pace(_rng) * float(MODEL_PACE.get(v.model_id, 1.0))
	patience = _rng.randf_range(2.0, 5.0)
	lane = graph.lane_offset(road)
	_offset = lane
	v.ai = self
	v.set_driver(body)


## A driver's taste for speed, times the road's speed: one in five dawdles, one in ten
## speeds, the rest drive about the limit.
static func pace(rng: RandomNumberGenerator) -> float:
	var k := rng.randf()
	if k < 0.2:
		return rng.randf_range(0.6, 0.8)
	if k > 0.9:
		return rng.randf_range(1.2, 1.4)
	return rng.randf_range(0.85, 1.1)


## Back on the network: the nearest drivable road within `radius` (wider if none), and the
## way along it that the car already faces.
func _refind(radius: float) -> bool:
	var fwd := -v.global_basis.z
	for r in [radius, radius * 3.0]:
		var near := graph.nearest(v.global_position, r, true)
		if int(near[0]) >= 0:
			road = near[0]
			s = graph.project(road, v.global_position)
			_next = []
			_dead_end = false
			_pass = 0.0
			lane = graph.lane_offset(road)
			if turning_round > 0.0:
				return true         # mid U-turn: keep the way we are turning to
			dir = -1 if graph.tangent(road, s, 1).dot(fwd) < 0.0 else 1
			if not graph.allowed(road, dir):
				dir = -dir          # facing the wrong way down a one-way street: turn with it
			return true
	return false


func is_active() -> bool:
	return is_instance_valid(v) and is_instance_valid(body) and v.driver == body and body.mode == Pedestrian.Mode.DRIVE


func _physics_process(delta: float) -> void:
	if not is_active():
		if is_instance_valid(v) and v.ai == self:
			v.ai = null
		queue_free()
		return
	if v.freeze:
		return
	var b := v.global_basis
	if fire_exit:
		v.throttle = 0.0
		v.handbrake = true
		if v.speed() < 4.0:
			var ped := eject(-b.x, false)
			if ped:
				ped.hear_gunshot(v.global_position)
		return
	if b.y.y < 0.4 or v.engine_dead or halted:
		v.throttle = 0.0
		v.handbrake = true
		return
	var fwd := -b.z
	var spd := v.forward_speed()
	# --- where are we along the road ---------------------------------------------------
	var tan := graph.tangent(road, s, dir)
	s = graph.project(road, v.global_position, s)
	var left := _remaining()
	turning_round = maxf(0.0, turning_round - delta)
	if left < 30.0 and _next.is_empty() and not _dead_end:
		_next = _pick_next()
		_dead_end = _next.is_empty()
	if left < 2.0:
		_take_next()
		tan = graph.tangent(road, s, dir)
		left = _remaining()
	# drifted off the line (pushed, a sharp junction): re-find our place
	var on_line := graph.lane_point(road, s, dir, _offset)
	if Vector2(on_line.x - v.global_position.x, on_line.z - v.global_position.z).length() > 6.0:
		_refind(20.0)
	# --- stuck: back off, the wheel the other way, then on along the nearest road -----------
	if _reverse_t > 0.0:
		_reverse_t -= delta
		v.handbrake = false
		v.throttle = -0.6
		v.steer_input = _rev_steer
		if _reverse_t <= 0.0:
			_refind(25.0)
			if _give_up:
				_give_up = false
				_turn_round()
		return
	# --- target speed: road class, bends ahead -------------------------------------------
	var want: float = float(SPEEDS.get(graph.kinds[road], 7.0)) * cruise
	var ahead_t := graph.tangent(road, s + 18.0 * dir, dir)
	var bend := acos(clampf(tan.dot(ahead_t), -1.0, 1.0))
	want *= clampf(1.0 - bend * 0.9, 0.35, 1.0)
	# the turn into the next road: slow to a corner speed in time (v² = vc² + 2·a·d)
	if not _next.is_empty() and left < 40.0:
		var nt := graph.tangent(_next[0], float(_next[1]) + 8.0 * int(_next[2]), _next[2])
		var turn := acos(clampf(graph.tangent(road, s + (left - 1.0) * dir, dir).dot(nt), -1.0, 1.0))
		var corner := lerpf(want, 3.5, clampf(turn / 1.4, 0.0, 1.0))
		want = minf(want, sqrt(corner * corner + 2.0 * 3.0 * maxf(left - 4.0, 0.0)))
	elif _dead_end:
		want = minf(want, sqrt(2.5 * 2.5 + 2.0 * 3.0 * maxf(left - 4.0, 0.0)))
	if turning_round > 0.0:
		want = minf(want, 3.0)
	# --- obstacles in the lane ---------------------------------------------------------------
	var hs: Vector3 = v.get_meta("half_size", Vector3(0.9, 0.9, 2.4))
	var look := 5.0 + maxf(spd, 0.0) * 1.6
	var block := _look(fwd, hs, look, 0.0)
	if block < INF:
		want = minf(want, maxf(0.0, (block - 3.0) * 0.7))
	# --- overtaking ---------------------------------------------------------------------------
	if spd < 0.6 and block < 9.0 and _pass <= 0.0:
		_wait += delta
		_blocked += delta
		_honk += delta
		v.horn = (_honk > 1.5 and _honk < 2.0) or (_blocked > patience + 3.0 and fmod(_honk, 3.0) < 0.3)
		var two_way := graph.allowed(road, -dir) or graph.lane_offset(road) > 0.5
		if _wait > patience and two_way and _lane_clear(hs, 30.0 if _blocked < patience + SQUEEZE_AFTER else 10.0):
			_pass = block + 14.0
			_wait = 0.0
		elif _blocked > patience + GIVE_UP_AFTER:
			# nothing is moving: back off, the wheel turned, and go back the other way
			_blocked = 0.0
			_wait = 0.0
			_give_up = true
			_reverse_t = GIVE_UP_REVERSE
			_rev_steer = 1.0 if _rng.randf() < 0.5 else -1.0
			gave_up += 1
	else:
		_wait = maxf(0.0, _wait - delta)
		if spd > 2.0:
			_blocked = maxf(0.0, _blocked - delta * 0.5)
		_honk = 0.0
		v.horn = false
	var target_off := lane
	if _pass > 0.0:
		target_off = -lane
		_pass -= maxf(spd, 0.0) * delta
		want = maxf(want, 5.0) if block > 6.0 else want
	_offset = move_toward(_offset, target_off, delta * 1.8)
	# --- steering: pure pursuit on the lane line ------------------------------------------
	var la := clampf(4.0 + absf(spd) * 0.7, 4.0, 14.0)
	var aim := _ahead(la, _offset)
	var local := v.global_transform.affine_inverse() * aim
	var ang := atan2(local.x, -local.z)
	v.steer_input = clampf(ang * 2.2, -1.0, 1.0)
	# --- throttle and brake ---------------------------------------------------------------
	# wanting to go, nothing in the way, not going: stuck
	if want > 1.5 and absf(spd) < 0.4 and block > 9.0:
		_stuck_t += delta
		if _stuck_t > STUCK_AFTER:
			_stuck_t = 0.0
			_reverse_t = REVERSE_FOR
			_rev_steer = -signf(v.steer_input) if absf(v.steer_input) > 0.1 else (1.0 if _rng.randf() < 0.5 else -1.0)
			unstuck += 1
	else:
		_stuck_t = maxf(0.0, _stuck_t - delta * 2.0)
	var err := want - spd
	if want < 0.3 and spd < 0.5:
		v.throttle = 0.0
		v.handbrake = true
	else:
		v.handbrake = false
		# ordinary drivers: never floor it (no wheelspin), brake firmly when needed
		v.throttle = clampf(err * 0.45, -1.0, 0.7)


## Distance to the nearest thing in front (INF if clear), side offset in metres.
func _look(fwd: Vector3, hs: Vector3, look: float, side: float) -> float:
	var space := v.get_world_3d().direct_space_state
	var right := v.global_basis.x
	var best := INF
	for k: float in LOOK_RAYS:
		var o := v.global_position + fwd * (hs.z + 0.2) + right * (k * hs.x + side) + Vector3.UP * 0.8
		var q := PhysicsRayQueryParameters3D.create(o, o + fwd * look, 2 | 4 | 32, [v.get_rid()])
		var r := space.intersect_ray(q)
		if not r.is_empty():
			if r.collider == body:
				continue
			best = minf(best, o.distance_to(r.position))
	return best


func _lane_clear(hs: Vector3, dist := 30.0) -> bool:
	var fwd := -v.global_basis.z
	return _look(fwd, hs, dist, -maxf(lane, 1.6) * 2.0) == INF


## Give up on this way: turn round and go back to the last junction (down a one-way street
## too: GTA drivers do that rather than sit in a jam), then on by the roads that allow it.
func _turn_round() -> void:
	dir = -dir
	_next = []
	_dead_end = false
	_pass = 0.0
	turning_round = 6.0


func _remaining() -> float:
	return graph.length(road) - s if dir > 0 else s


## A point `dist` ahead along the route (into the next road past this one's end), offset
## to the right of the travel direction.
func _ahead(dist: float, off: float) -> Vector3:
	var left := _remaining()
	if dist <= left or _next.is_empty():
		return graph.lane_point(road, s + dist * dir, dir, off)
	var nr: int = _next[0]
	var nd: int = _next[2]
	return graph.lane_point(nr, float(_next[1]) + (dist - left) * nd, nd, graph.lane_offset(nr) * signf(off) if absf(off) > 0.1 else 0.0)


func _take_next() -> void:
	if _next.is_empty():
		_next = _pick_next()
	if _next.is_empty():
		# dead end: turn round, slowly (a three-point turn would be nicer)
		dir = -dir
		_dead_end = false
		turning_round = 5.0
		return
	road = _next[0]
	s = _next[1]
	dir = _next[2]
	_next = []
	_dead_end = false
	lane = graph.lane_offset(road)
	_pass = 0.0


func _pick_next() -> Array:
	var here := graph.tangent(road, s, dir)
	var opts := graph.continuations(road, dir, true).filter(func(o: Array) -> bool: return graph.is_drivable(o[0]))
	if opts.is_empty():
		return []
	# mostly straight on, sometimes a turn
	var best: Array = opts[0]
	var best_w := -INF
	for o: Array in opts:
		var t := graph.tangent(o[0], o[1], o[2])
		var w := t.dot(here) + _rng.randf() * 1.2
		if w > best_w:
			best_w = w
			best = o
	return best


## The player pulls the driver out (Player carjacking): out of the seat, thrown down.
## The car caught fire (VehicleDamage): brake, then out and away from it.
func bail_from_fire() -> void:
	fire_exit = true


func eject(outward: Vector3, limp := true) -> Pedestrian:
	if not is_instance_valid(body):
		return null
	var p := body
	var gt := p.global_transform
	p.reparent(home if home and is_instance_valid(home) else v.get_parent(), false)
	# out through the open door, a little behind it (the door swings forward)
	var at := gt.origin + outward * 1.1 + v.global_basis.z * 0.6 + Vector3.UP * 0.1
	p.global_transform = Transform3D(Basis(Vector3.UP, gt.basis.get_euler().y), at)
	p.reset_physics_interpolation()
	p.mode = Pedestrian.Mode.STAND
	p._shape.disabled = false
	p.model.position = Vector3.ZERO
	v.set_driver(null)
	v.ai = null
	if limp:
		p.thrown_out(outward)
	p.graph = graph
	var near := graph.nearest(p.global_position, 30.0)
	p.road = near[0]
	p.s = near[1]
	queue_free()
	return p
