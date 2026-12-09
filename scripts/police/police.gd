class_name Police
extends Pedestrian
## A Policía Nacional officer on foot (blue shirt, navy trousers). On patrol they walk the
## sidewalks like anyone else; while the player is wanted (Wanted) they chase: at one star
## with the nightstick out, running the player down to arrest them (BUSTED on foot if you stop
## or walk; keep running and they club you), from two stars with the pistol, stopping within
## range to shoot, the aim worse with distance and with a moving target.
## Hurt or shot at, they keep coming (no running away like the public).

const CHASE_SPEED := 5.4          # a bit slower than the player's jog: you can outrun them
const ARREST_RANGE := 1.4
const SHOOT_RANGE := 22.0
const SHOOT_CLOSE := 9.0          # nearer than this they keep their distance and shoot
const DAMAGE := 6.0
const CLUB_DAMAGE := 8.0
const CLUB_RATE := 1.1
const SURRENDER_SPEED := 2.2      # the player slower than this next to a cop at one star: cuffed
const EYE := 1.6

var chasing := false
var target: Player

var _gun: Node3D                  # the pistol (two stars and up)
var _stick: Node3D                # the nightstick (one star)
var _fire_cd := 1.0
var _club_t := -1.0               # >= 0: a nightstick swing under way
var _stuck := 0.0
var _side_t := 0.0
var _side_dir := Vector3.ZERO
var _last := Vector3.ZERO


static func create_cop(rng: RandomNumberGenerator) -> Police:
	var p: Police = Pedestrian._build(Police.new(), rng) as Police
	p.name = "Police"
	CharacterSkin.apply_police(p.model.get_child(0), p._rng)
	p.add_to_group("police", true)
	p.walk_speed = 1.2
	p._add_gun()
	return p


func _add_gun() -> void:
	if _skel == null or _skel.find_bone("DEF-hand.R") < 0:
		return
	var holder := BoneAttachment3D.new()
	holder.bone_name = "DEF-hand.R"
	_skel.add_child(holder)
	var pivot := Node3D.new()
	var z := -Gunplay.HAND_BARREL.normalized()
	var y := Gunplay.HAND_UP.normalized()
	var x := y.cross(z).normalized()
	y = z.cross(x).normalized()
	pivot.transform = Transform3D(Basis(x, y, z), Gunplay.HAND_GRIP)
	holder.add_child(pivot)
	_gun = WeaponModel.build("pistol")
	_gun.visible = false
	pivot.add_child(_gun)
	_stick = WeaponModel.build("nightstick")
	_stick.visible = false
	pivot.add_child(_stick)


## The weapon out for this wanted level ("" on patrol).
func _arm(lvl: int) -> void:
	if _gun:
		_gun.visible = chasing and lvl >= 2
	if _stick:
		_stick.visible = chasing and lvl <= 1


func start_chase(p: Player) -> void:
	if is_down() or mode == Mode.DRIVE:
		return
	target = p
	chasing = true
	_fire_cd = _rng.randf_range(0.8, 1.6)
	_arm(Wanted.instance.level() if Wanted.instance else 1)


## No longer wanted: back to walking the beat (or standing about, off the network).
func stand_down() -> void:
	chasing = false
	target = null
	_club_t = -1.0
	_arm(0)
	if is_down():
		return
	mode = Mode.WALK if graph and road >= 0 else Mode.STAND
	_play_for_mode()


## Line of sight from the eyes to the player's chest (nothing solid in between).
func sees(p: Node3D) -> bool:
	var from := global_position + Vector3.UP * EYE
	var to := p.global_position + Vector3.UP * 1.3
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _physics_process(delta: float) -> void:
	if not chasing or is_down() or mode == Mode.DRIVE or not is_instance_valid(target):
		super(delta)
		return
	_t += delta
	_lod(delta)
	_burning(delta)
	if _stun > 0.0:
		_stun -= delta
		_gravity_only(delta)
		return
	_chase(delta)


func _chase(delta: float) -> void:
	var lvl := Wanted.instance.level() if Wanted.instance else 1
	var tp := target.global_position
	var to := tp - global_position
	to.y = 0.0
	var d := to.length()
	var on_foot := target.vehicle == null
	var can_see := d < SHOOT_RANGE and sees(target)
	var want := Vector3.ZERO
	var aiming := false
	_arm(lvl)
	if lvl <= 1:
		# arrest: run right up; anyone who gives up (stops, walks) is cuffed, anyone still
		# running gets the nightstick
		if d > ARREST_RANGE * 0.8:
			want = to.normalized() * CHASE_SPEED
		if d < ARREST_RANGE and on_foot and not target.stats.is_dead() and Wanted.instance:
			if target.horizontal_speed() < SURRENDER_SPEED:
				Wanted.instance.arrest()
			elif _club_t < 0.0 and _fire_cd <= 0.0:
				_club_t = 0.0
				_fire_cd = CLUB_RATE
		_fire_cd -= delta
	else:
		if can_see and d < SHOOT_RANGE:
			aiming = true
			if d > SHOOT_CLOSE:
				want = to.normalized() * CHASE_SPEED * 0.35    # edging in while shooting
		else:
			want = to.normalized() * CHASE_SPEED
	# blocked by something: step along it for a moment
	if _side_t > 0.0:
		_side_t -= delta
		want = _side_dir * CHASE_SPEED * 0.8
	velocity.x = want.x
	velocity.z = want.z
	velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
	move_and_slide()
	_stuck += delta
	if _stuck > 1.0:
		if want.length() > 1.0 and global_position.distance_to(_last) < 0.5:
			var n := get_wall_normal() if is_on_wall() else to.normalized().cross(Vector3.UP)
			var side := n.cross(Vector3.UP).normalized()
			_side_dir = side if _rng.randf() < 0.5 else -side
			_side_t = 0.9
		_stuck = 0.0
		_last = global_position
	if _club_t >= 0.0:
		_club(delta, d)
		return
	var face := to if (aiming or want.length() < 0.5) else want
	if face.length() > 0.05:
		model.rotation.y = lerp_angle(model.rotation.y, atan2(-face.x, -face.z), 1.0 - exp(-10.0 * delta))
	if aiming:
		_play("Pistol_Aim_Neutral")
		_fire_cd -= delta
		if _fire_cd <= 0.0:
			_fire_cd = _rng.randf_range(0.8, 1.4)
			_shoot(d)
	elif want.length() > 1.0:
		_play("Jog_Fwd", want.length() / 4.5)
	else:
		_play("Pistol_Idle" if anim and anim.has_animation("Pistol_Idle") else "Idle")


## A nightstick swing at the player: lands 0.3 s in if they're still within reach.
func _club(delta: float, d: float) -> void:
	var was := _club_t
	_club_t += delta
	_play("Sword_Attack", 1.5)
	var to := target.global_position - global_position
	model.rotation.y = lerp_angle(model.rotation.y, atan2(-to.x, -to.z), 1.0 - exp(-12.0 * delta))
	if was < 0.3 and _club_t >= 0.3 and d < ARREST_RANGE + 0.8 and target.vehicle == null:
		target.stats.damage(CLUB_DAMAGE, "melee")
		var away := Vector3(to.x, 0, to.z).normalized()
		target.velocity += away * 3.0
	if _club_t > 0.65:
		_club_t = -1.0


func _muzzle() -> Vector3:
	if _gun and _gun.is_visible_in_tree():
		return _gun.global_position + (-_gun.global_basis.z) * 0.2
	return global_position + Vector3.UP * 1.4 - model.global_basis.z * 0.5


## One pistol shot at the player: a hit now and then, worse far off and at a moving target.
func _shoot(d: float) -> void:
	var from := _muzzle()
	var chest := target.global_position + Vector3.UP * 1.3
	var moving := target.horizontal_speed() if target.vehicle == null else 6.0
	var chance := clampf(0.6 - d * 0.015 - moving * 0.04, 0.08, 0.6)
	var hit := _rng.randf() < chance
	var end := chest
	if not hit:
		end += Vector3(_rng.randf_range(-1.5, 1.5), _rng.randf_range(-0.8, 1.2), _rng.randf_range(-1.5, 1.5))
		end = from + (end - from).normalized() * (d + 25.0)
		var r := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, end, 1 | 4, [get_rid()]))
		if not r.is_empty():
			end = r.position
	else:
		target.stats.damage(DAMAGE * (0.4 if target.vehicle else 1.0), "bullet")
	GunSound.play_at(get_parent(), from, "pistol", -3.0)
	Gunplay.tracer(get_parent(), from, end)
	# the public runs from it
	for p in get_tree().get_nodes_in_group("pedestrians"):
		if p != self and not p.is_in_group("police") and (p as Node3D).global_position.distance_to(from) < 30.0:
			p.call("hear_gunshot", from)


## GTA: a dead cop leaves the pistol behind (with a clip or two), as well as the cash.
func drop_cash_bundles(total: int) -> void:
	super(total)
	# what was in the hand (the nightstick at one star, otherwise the pistol)
	var id := "nightstick" if _stick and _stick.visible else "pistol"
	var g := Pickup.make(id, 0, 0.0)
	g.lifetime = 60.0
	get_parent().add_child(g)
	g.global_position = global_position + Vector3(_rng.randf_range(-0.6, 0.6), 0, _rng.randf_range(-0.6, 0.6))
	g.reset_physics_interpolation()
	if _gun:
		_gun.visible = false
	if _stick:
		_stick.visible = false


## Hurt while chasing: a stagger, then straight back at it (no running off).
func _flee_from(p: Vector3) -> void:
	if chasing:
		return
	super(p)


## Cops don't panic at gunfire: the Wanted system decides whether to come after the player.
func hear_gunshot(_from: Vector3) -> void:
	pass
