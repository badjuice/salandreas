class_name Pedestrian
extends CharacterBody3D
## A person in the street (the same mannequin as the player, in everyday clothes from
## CharacterSkin.apply_outfit). They walk the sidewalks of the road network (RoadGraph), stand,
## chat or sit at fixed spots (the quay, the stadium stand), drive traffic cars (seated, for
## TrafficDriver), and react like GTA peds: hit by a car or punched hard they go down as a
## ragdoll; hurt but alive they get up and run; out of health they stay down.

const MODEL := preload("res://assets/characters/ual/AnimationLibrary_Godot_Standard.gltf")
const LAYER := 32                       # physics layer 6: pedestrians
const RADIUS := 0.3
const HEIGHT := 1.8
const WALK := 1.15
const RUN := 3.9
const GRAVITY := 22.0

enum Mode { WALK, STAND, TALK, SIT, FLEE, RAGDOLL, DEAD, DRIVE, FIGHT }

var mode := Mode.WALK
var health := MAX_HEALTH
const MAX_HEALTH := 100.0
## A body stays this long (s), or until the player is BODY_FAR away, then goes with its blood.
const BODY_LIFE := 120.0
const BODY_FAR := 100.0
var graph: RoadGraph
var road := -1
var s := 0.0
var dir := 1
var side := 1.0                          # +1: right-hand sidewalk of the travel direction
var walk_speed := WALK
var model: Node3D
var anim: AnimationPlayer
var ragdoll: Ragdoll
var threat := Vector3.INF                # what we run from

var _skel: Skeleton3D
var _hips := -1
var _shape: CollisionShape3D
var _t := 0.0
var _stuck_t := 0.0
var _last_pos := Vector3.ZERO
var _rise := -1.0
var _clip := ""
var _rng := RandomNumberGenerator.new()
var _burn := 0.0                         # on fire: seconds left
var _burn_fx: CPUParticles3D
var _dead_t := 0.0
var _body_t := 0.0                # time lying dead
var _cash_dropped := false
var _pool: Decal = null           # the one blood pool under the body

# fighting back (GTA SA: hit someone and, unless you've a gun out, they often hit back)
const FIGHT_REACH := 1.15                # stands this close to swing
const FIGHT_GIVE_UP := 28.0              # further than this: lets it go
const FIGHT_LONGEST := 30.0              # seconds before they've had enough
const SWING_LAND := 0.28                 # the punch connects this far into the swing
const SWING_TIME := 0.62
var temper := 0.0                        # 0..1, rolled once: who fights back and how hard
var foe: Player = null
var _swing_t := -1.0
var _swing_cd := 0.0
var _swing_n := 0


static func create(rng: RandomNumberGenerator) -> Pedestrian:
	return _build(Pedestrian.new(), rng)


## Body, model, collision and outfit for a new person (or a Police, which extends this).
static func _build(p: Pedestrian, rng: RandomNumberGenerator) -> Pedestrian:
	p._rng.seed = rng.randi()
	p.name = "Pedestrian"
	p.collision_layer = LAYER
	p.collision_mask = 1 | 2 | 4 | LAYER
	p.floor_snap_length = 0.4
	p.floor_max_angle = deg_to_rad(50.0)
	p._shape = CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = RADIUS
	cap.height = HEIGHT
	p._shape.shape = cap
	p._shape.position.y = HEIGHT * 0.5
	p.add_child(p._shape)
	p.model = Node3D.new()
	p.model.name = "Model"
	p.add_child(p.model)
	var m := MODEL.instantiate()
	# the mannequin faces +z; everything here (walking, spots, seats) faces the model's -z,
	# like the player's (whose scene turns it round the same way)
	m.rotation.y = PI
	p.model.add_child(m)
	p.anim = m.find_child("AnimationPlayer", true, false) as AnimationPlayer
	p._skel = m.find_child("Skeleton3D", true, false) as Skeleton3D
	CharacterSkin.apply_outfit(m, p._rng)
	p.walk_speed = p._rng.randf_range(0.95, 1.3)
	p.add_to_group("pedestrians", true)
	return p


## What they carry: mostly $20-120, sometimes $150-400, rarely a fat roll of $500-1500.
func cash_on_body() -> int:
	var r := _rng.randf()
	if r < 0.04:
		return _rng.randi_range(500, 1500)
	if r < 0.2:
		return _rng.randi_range(150, 400)
	return _rng.randi_range(20, 120)


## The cash falls out in a few bundles round the body: the bigger the sum, the more of them.
func drop_cash_bundles(total: int) -> void:
	var n := 1
	if total > 400:
		n = _rng.randi_range(3, 4)
	elif total > 120:
		n = _rng.randi_range(2, 3)
	elif total > 60 and _rng.randf() < 0.4:
		n = 2
	var left := total
	var a0 := _rng.randf() * TAU
	for i in n:
		var part := left if i == n - 1 else maxi(5, roundi(float(total) / n * _rng.randf_range(0.7, 1.3)))
		part = mini(part, left - (n - 1 - i) * 5)
		left -= part
		var off := Vector3.ZERO if n == 1 else Vector3(cos(a0 + TAU * i / n), 0, sin(a0 + TAU * i / n)) * _rng.randf_range(0.7, 1.1)
		Pickup.drop_cash(get_parent(), global_position + off, part)


## The dead are cleared away after BODY_LIFE seconds, or once the player is far off (and
## not looking, as far as that goes: BODY_FAR is beyond the people's draw distance).
func _body_gone_check() -> void:
	var far := false
	if Vehicle.focus and is_instance_valid(Vehicle.focus):
		far = global_position.distance_to(Vehicle.focus.global_position) > BODY_FAR
	if _body_t > BODY_LIFE or (far and _body_t > 5.0):
		remove_body()


## Takes the body and its blood pool away.
func remove_body() -> void:
	if is_instance_valid(_pool):
		_pool.queue_free()
	queue_free()


func _ready() -> void:
	temper = _rng.randf()
	if _skel:
		_hips = _skel.find_bone("DEF-hips")
	_play_for_mode()


## Put on a sidewalk: road r at distance s, walking in direction d (+1/-1).
func place_on_road(g: RoadGraph, r: int, at_s: float, d: int) -> void:
	graph = g
	road = r
	s = at_s
	dir = d
	side = 1.0 if _rng.randf() < 0.5 else -1.0
	global_position = _walk_point(0.0)
	mode = Mode.WALK
	_play_for_mode()


## Stays at a spot: "stand", "talk" or "sit" (pos is the seat top for "sit").
func place_at(t: Transform3D, pose: String) -> void:
	global_transform = Transform3D(Basis(Vector3.UP, t.basis.get_euler().y), t.origin)
	mode = {"sit": Mode.SIT, "talk": Mode.TALK}.get(pose, Mode.STAND)
	if mode == Mode.SIT:
		_shape.disabled = true
	_play_for_mode()


func is_down() -> bool:
	return mode in [Mode.RAGDOLL, Mode.DEAD]


func is_dead() -> bool:
	return mode == Mode.DEAD or (mode == Mode.RAGDOLL and health <= 0.0)


# -------------------------------------------------------------------- moving --

const ANIM_FAR := 70.0                  # further than this: pose frozen
const HIDE_FAR := 160.0                 # further than this: not drawn
var _lod_t := 0.0


## Far from the player: stop animating (and drawing) people nobody can make out.
func _lod(delta: float) -> void:
	_lod_t -= delta
	if _lod_t > 0.0 or Vehicle.focus == null or not is_instance_valid(Vehicle.focus):
		return
	_lod_t = 0.5 + _rng.randf() * 0.2
	var d := global_position.distance_to(Vehicle.focus.global_position)
	if anim:
		anim.active = d < ANIM_FAR or is_down()
	model.visible = d < HIDE_FAR


func _physics_process(delta: float) -> void:
	_t += delta
	_lod(delta)
	_burning(delta)
	# GTA: the dead drop their cash (once they've come to rest)
	if health <= 0.0 and not _cash_dropped and mode != Mode.DRIVE:
		_dead_t += delta
		if _dead_t > 1.2:
			_cash_dropped = true
			drop_cash_bundles(cash_on_body())
	if mode == Mode.DEAD:
		_body_t += delta
		_body_gone_check()
	if _stun > 0.0 and mode not in [Mode.RAGDOLL, Mode.DEAD, Mode.DRIVE]:
		_stun -= delta           # staggering from a punch: rooted to the spot
		return
	match mode:
		Mode.WALK:
			_walk(delta, walk_speed)
		Mode.FLEE:
			_walk(delta, RUN)
			if _t > 7.0:
				mode = Mode.WALK
				_play_for_mode()
		Mode.STAND, Mode.TALK:
			_gravity_only(delta)
		Mode.SIT:
			model.position = _hip_align()
		Mode.FIGHT:
			_fight(delta)
		Mode.RAGDOLL, Mode.DEAD:
			_ragdoll_update(delta)
		Mode.DRIVE:
			position = Vector3.ZERO
			rotation = Vector3.ZERO
			model.rotation = Vector3.ZERO
			model.position = _hip_align()


func _walk_point(ahead: float) -> Vector3:
	var w := graph.widths[road] * 0.5
	var sw := graph.sidewalks[road]
	var off := (w + sw * 0.5) if sw > 0.0 else (w + 0.7)
	return graph.lane_point(road, s + ahead * dir, dir, off * side)


func _walk(delta: float, spd: float) -> void:
	if graph == null or road < 0:
		_gravity_only(delta)
		return
	s += spd * delta * dir
	var len := graph.length(road)
	if (dir > 0 and s > len - 0.5) or (dir < 0 and s < 0.5):
		_next_road()
	var target := _walk_point(1.6)
	var to := target - global_position
	to.y = 0.0
	var want := to.normalized() * spd if to.length() > 0.05 else Vector3.ZERO
	# fell behind the walk point (blocked): wait for it rather than cut corners
	if to.length() > 3.5:
		s -= spd * delta * dir * 0.8
	velocity.x = want.x
	velocity.z = want.z
	velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
	move_and_slide()
	if want.length() > 0.1:
		model.rotation.y = lerp_angle(model.rotation.y, atan2(-want.x, -want.z), 1.0 - exp(-8.0 * delta))
	# stuck against something for a while: turn round
	_stuck_t += delta
	if _stuck_t > 2.0:
		if global_position.distance_to(_last_pos) < 0.6:
			dir = -dir
		_stuck_t = 0.0
		_last_pos = global_position


func _next_road() -> void:
	var opts := graph.continuations(road, dir)
	if opts.is_empty():
		dir = -dir
		return
	var pick: Array = opts[_rng.randi() % opts.size()]
	road = pick[0]
	s = pick[1]
	dir = pick[2]


func _gravity_only(delta: float) -> void:
	velocity.x = 0.0
	velocity.z = 0.0
	velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
	move_and_slide()


func _play_for_mode() -> void:
	if anim == null:
		return
	match mode:
		Mode.WALK:
			_play("Walk", walk_speed / 1.8)
		Mode.FLEE:
			_play("Jog_Fwd", RUN / 4.5)
		Mode.STAND:
			_play("Idle")
		Mode.TALK:
			_play("Idle_Talking")
		Mode.SIT:
			_play("Sitting_Idle")
		Mode.DRIVE:
			_play("Driving")


func _play(clip: String, speed := 1.0) -> void:
	if anim == null or not anim.has_animation(clip):
		return
	if _clip != clip:
		var first := _clip == ""
		anim.play(clip, 0.0 if first else 0.25)
		# start a loop at a random point the first time, so a crowd doesn't move in step
		# (later changes cross-fade from where the last clip was; seeking would cut that)
		if first and anim.get_animation(clip).loop_mode != Animation.LOOP_NONE:
			anim.seek(_rng.randf() * anim.current_animation_length, false)
		_clip = clip
	anim.speed_scale = speed


func _hip_align() -> Vector3:
	if _skel == null or _hips < 0:
		return Vector3(0, -0.95, 0)
	var hips_world := _skel.global_transform * _skel.get_bone_global_pose(_hips).origin
	var hips_local := global_transform.affine_inverse() * hips_world
	return model.position - hips_local


# ---------------------------------------------------------------- violence --

## Called by Vehicle when it runs into us.
func hit_by_vehicle(v: Node3D, vel: Vector3) -> void:
	if mode == Mode.DRIVE:
		return
	var spd := vel.length()
	if spd < Vehicle.HIT_SPEED:
		# a nudge: step out of the way
		_flee_from(v.global_position)
		return
	var was_alive := health > 0.0
	health -= (spd - 3.0) * 20.0
	if v is Vehicle and (v as Vehicle).driver is Player:
		_report_crime(was_alive)
	Blood.run_over(get_parent(), global_position, vel)
	var side_kick := vel.cross(Vector3.UP).normalized() * (1.0 if randf() < 0.5 else -1.0)
	_go_limp(vel * 0.75 + Vector3.UP * minf(spd * 0.35, 5.0), (vel.normalized() + side_kick * 0.3) * spd * 6.0)


## The player hurt (or killed) us: tell the police (Wanted).
func _report_crime(was_alive: bool) -> void:
	var cop := is_in_group("police")
	if was_alive and health <= 0.0:
		Wanted.report("kill_cop" if cop else "kill", global_position)
	elif was_alive:
		Wanted.report("assault_cop" if cop else "assault", global_position)


## Called by the player's punches and kicks (Player._melee_strike).
var _stun := 0.0
var _hit_token := 0     # the latest hit; a stagger only ends in flight if no hit came after


func take_hit(damage: float, by: Node3D, kind: String) -> void:
	var from := by.global_position
	if mode == Mode.DRIVE or is_down():
		if is_down() and ragdoll:
			ragdoll.push((global_position - from).normalized() * 40.0)
		return
	var was_alive := health > 0.0
	health -= damage
	if by is Player:
		_report_crime(was_alive)
	var away := global_position - from
	away.y = 0.0
	away = away.normalized()
	var heavy := kind in ["kick", "hook", "explosion"]
	if health <= 0.0 or heavy or _rng.randf() < 0.08:
		_go_limp(away * (3.2 if kind == "hook" else 2.5) + Vector3.UP * 1.0, away * (90.0 if heavy else 50.0))
	else:
		# stagger: rocked back, rooted to the spot long enough for the next hit of a combo;
		# runs off once the hits stop
		_play("Hit_Chest")
		_clip = ""
		_hit_token += 1
		_stun = 0.9
		var token := _hit_token
		_swing_t = -1.0
		get_tree().create_timer(0.9).timeout.connect(func() -> void:
			if is_instance_valid(self) and not is_down() and token == _hit_token:
				if by is Player and fights_back(by):
					start_fight(by)
				else:
					_flee_from(from))


## Gunfire nearby (GTA panic): anyone walking, standing about or chatting runs from it.
## People sitting down and the ones already running or down are left as they are.
func hear_gunshot(from: Vector3) -> void:
	if mode == Mode.FIGHT:
		if temper < 0.9 or health < 50.0:     # only the hardest keep swinging through gunfire
			stop_fight()
			_flee_from(from)
		return
	if mode in [Mode.WALK, Mode.STAND, Mode.TALK] and _stun <= 0.0:
		if graph and road < 0:
			# standing at a spot off the network: run for the nearest sidewalk
			var near := graph.nearest(global_position, 30.0)
			if int(near[0]) >= 0:
				road = near[0]
				s = near[1]
		_flee_from(from)
	elif mode == Mode.FLEE:
		threat = from
		_t = 0.0


## A grenade nearby: hurt by `damage`, thrown away from the blast (f: 0 at the edge, 1 at
## the middle).
func blast(from: Vector3, damage: float, f: float) -> void:
	if mode == Mode.DRIVE:
		return
	health -= damage
	var away := global_position - from
	away.y = 0.0
	away = away.normalized() if away.length() > 0.01 else Vector3.FORWARD
	if is_down():
		if ragdoll:
			ragdoll.push(away * 90.0 * f + Vector3.UP * 60.0 * f)
		return
	_stun = 0.0
	_go_limp(away * (3.0 + 9.0 * f) + Vector3.UP * (2.0 + 6.0 * f), (away + Vector3.UP * 0.6) * 140.0 * f)


## Caught in a fire (a molotov): burns for a few seconds, running from it; it kills unless
## they were nearly unhurt and it was brief.
func ignite(from: Vector3) -> void:
	if mode == Mode.DRIVE:
		return
	if _burn <= 0.0:
		_burn_fx = FirePatch.flame_particles(0.45, 16, 0.3)
		_burn_fx.position = Vector3.UP * 1.0
		add_child(_burn_fx)
	_burn = 5.0
	if not is_down() and mode != Mode.FLEE:
		_stun = 0.0
		_flee_from(from)


func _burning(delta: float) -> void:
	if _burn <= 0.0:
		return
	_burn -= delta
	health -= 20.0 * delta
	if _burn_fx:
		_burn_fx.global_position = (ragdoll.hips() if is_down() and ragdoll else global_position + Vector3.UP)
	if health <= 0.0 and not is_down():
		_go_limp(velocity * 0.5 + Vector3.UP, -model.global_basis.z * 30.0)
	if _burn <= 0.0 and _burn_fx:
		_burn_fx.queue_free()
		_burn_fx = null


# ------------------------------------------------------------------ fighting --
## Would they square up to the player after a hit? Not with a gun out (then they run), not
## when badly hurt, and only the hot-headed (about 60 % of people).
func fights_back(p: Player) -> bool:
	if is_in_group("police") or p == null or p.stats.is_dead() or p.vehicle != null:
		return false
	if p.gun and p.gun.is_armed():
		return false
	return temper > 0.4 and health > 35.0


func start_fight(p: Player) -> void:
	_snap_to_sidewalk()
	foe = p
	mode = Mode.FIGHT
	_t = 0.0
	_swing_t = -1.0
	_swing_cd = _rng.randf_range(0.15, 0.4)     # the first one comes quick
	_clip = ""


## Back to walking the sidewalks (or standing, off the network).
func stop_fight() -> void:
	foe = null
	_swing_t = -1.0
	_snap_to_sidewalk()
	mode = Mode.WALK if graph and road >= 0 else Mode.STAND
	_play_for_mode()


func _snap_to_sidewalk() -> void:
	if graph == null:
		return
	var near := graph.nearest(global_position, 40.0)
	if int(near[0]) >= 0:
		road = near[0]
		s = near[1]


func _fight(delta: float) -> void:
	if not is_instance_valid(foe) or foe.stats.is_dead() or foe.vehicle != null:
		stop_fight()
		return
	var to := foe.global_position - global_position
	to.y = 0.0
	var d := to.length()
	if d > FIGHT_GIVE_UP or _t > FIGHT_LONGEST:
		stop_fight()
		return
	if health < 30.0:                           # beaten: give up and run
		foe = null
		_flee_from(global_position - to)
		return
	var face := to.normalized() if d > 0.01 else -model.global_basis.z
	model.rotation.y = lerp_angle(model.rotation.y, atan2(-face.x, -face.z), 1.0 - exp(-12.0 * delta))
	var want := Vector3.ZERO
	if _swing_t >= 0.0:
		_swing(delta, d, face)
	elif d > FIGHT_REACH:
		var spd := RUN if d > 3.5 else WALK * 1.8
		want = face * spd
		_play("Jog_Fwd" if d > 3.5 else "Walk", spd / (4.5 if d > 3.5 else 1.8))
	else:
		_play("Punch_Enter")                    # fists up (the clip ends in the guard)
		_swing_cd -= delta
		if _swing_cd <= 0.0:
			_swing_t = 0.0
			_swing_n += 1
			_clip = ""
	velocity.x = want.x
	velocity.z = want.z
	velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
	move_and_slide()


## A jab or a cross at the player: lands SWING_LAND in if they're still in front and in reach.
func _swing(delta: float, d: float, face: Vector3) -> void:
	var was := _swing_t
	_swing_t += delta
	var cross := _swing_n % 3 == 0
	_play("Punch_Cross" if cross else "Punch_Jab", 1.3)
	if was < SWING_LAND and _swing_t >= SWING_LAND and d < FIGHT_REACH + 0.45:
		var dmg := (7.0 if cross else 4.5) * (0.8 + temper * 0.5)
		foe.stats.damage(dmg, "melee")
		foe.velocity += face * (2.6 if cross else 1.4)
		if foe.camera_rig:
			foe.camera_rig.shake(0.25 if cross else 0.15)
		Fx.placed(_punch_dust(foe.global_position + Vector3.UP * 1.3 - face * 0.25))
	if _swing_t > SWING_TIME:
		_swing_t = -1.0
		_swing_cd = _rng.randf_range(0.5, 1.3) * (1.4 - temper * 0.6)


func _punch_dust(at: Vector3) -> CPUParticles3D:
	var p := Fx.particles("dust", 5, 0.35, Vector2(0.12, 0.3))
	p.one_shot = true
	p.explosiveness = 1.0
	p.initial_velocity_min = 0.6
	p.initial_velocity_max = 1.4
	p.spread = 180.0
	get_parent().add_child(p)
	p.global_position = at
	p.finished.connect(p.queue_free)
	return p


func _flee_from(p: Vector3) -> void:
	threat = p
	if graph and road >= 0:
		# run along the sidewalk, whichever way leads away
		var t := graph.tangent(road, s, dir)
		if t.dot(global_position - p) < 0.0:
			dir = -dir
	mode = Mode.FLEE if graph and road >= 0 else mode
	_t = 0.0
	_play_for_mode()


## Pulled out of a car by the player (carjacking): thrown down beside the door.
func thrown_out(dir_out: Vector3) -> void:
	_go_limp(dir_out * 3.5 + Vector3.UP * 1.5, dir_out * 60.0)


func _go_limp(vel: Vector3, impulse: Vector3) -> void:
	if ragdoll == null and _skel:
		# built on first use: a dozen physics bodies per person adds up in a crowd
		ragdoll = Ragdoll.create(_skel)
	if ragdoll == null:
		return
	mode = Mode.RAGDOLL
	_t = 0.0
	_rise = -1.0
	_shape.disabled = true
	velocity = Vector3.ZERO
	model.position = Vector3.ZERO
	ragdoll.start(vel, impulse)


func _ragdoll_update(delta: float) -> void:
	ragdoll.tick(delta)
	if _rise < 0.0:
		var hips := ragdoll.hips()
		var r := get_world_3d().direct_space_state.intersect_ray(
			PhysicsRayQueryParameters3D.create(hips + Vector3.UP * 0.5, hips + Vector3.DOWN * 3.0, 1))
		global_position = Vector3(hips.x, (r.position as Vector3).y if not r.is_empty() else hips.y - 0.2, hips.z)
		if health <= 0.0:
			if mode != Mode.DEAD:
				mode = Mode.DEAD
				# one pool spreads under the body once it has come to rest, then stops
				get_tree().create_timer(1.5).timeout.connect(func() -> void:
					if is_instance_valid(self) and ragdoll and _pool == null:
						_pool = Blood.pool(get_parent(), ragdoll.hips()))
			return
		if ragdoll.settled() and ragdoll.time() > 1.5:
			var head: Vector3 = ragdoll.bodies[3].global_position if ragdoll.bodies.size() > 3 else hips
			var d := (hips - head) if ragdoll.face_up() else (head - hips)
			d.y = 0.0
			if d.length() > 0.05:
				model.global_rotation.y = atan2(-d.x, -d.z)
			_rise = 0.0
			_play("Crouch_Idle")
		return
	_rise += delta
	ragdoll.sim.influence = 1.0 - smoothstep(0.0, 0.9, _rise)
	if _rise >= 1.3:
		ragdoll.stop()
		_shape.disabled = false
		# back on the sidewalk, running
		if graph and road >= 0:
			var near := graph.nearest(global_position, 30.0)
			if int(near[0]) >= 0:
				road = near[0]
				s = near[1]
		_flee_from(threat if threat != Vector3.INF else global_position - model.global_basis.z)
		if mode != Mode.FLEE:
			mode = Mode.STAND
			_play_for_mode()
