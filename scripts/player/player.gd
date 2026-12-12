class_name Player
extends CharacterBody3D
## Third-person on-foot controller, GTA style: move relative to the camera, the character
## turns to face where it's going.
##   Shift sprint · Alt walk · Space jump (coyote time, buffering, variable height)
##   C / Ctrl crouch (toggle) — while running it's a roll; Q rolls too
##   Space at a low wall: spinning vault over it (thin walls) or climb onto it (thick ones)
##   jump at a wall: grab the ledge, A/D shimmy, W/Space climb up, S/C let go
##   walk into a ladder: climb it with W/S, Space jumps off
##   deep water: swim on the surface; C dives, then the camera steers, Space rises, C sinks
##   fists: hold RMB for the fighting stance (face the camera, strafe), LMB punches (jab and
##   cross in turn), F kicks, Space dodges (a quick roll)
##   guns (Gunplay): RMB aims over the shoulder, LMB fires (hip fire without RMB), R reloads,
##   the mouse wheel switches weapons
##
## Future hooks: `input_enabled` (vehicles/cutscenes take over), `weapon_holder`
## (a BoneAttachment3D on the right hand), and `move_input`/`sprint_input`/... which tests or
## AI can drive directly when `use_device_input` is false.

signal jumped
signal landed(fall_speed: float)
signal state_changed(state: int)

enum State { GROUND, AIR, ROLL, VAULT, HANG, CLIMB_UP, LADDER, SWIM, DIVE, PUNCH, KICK, ENTER_VEHICLE, DRIVE, EXIT_VEHICLE, BAIL, DEAD, RAGDOLL, SLIDE, PUSH }

@export_group("Speeds")
@export var walk_speed := 2.0
@export var jog_speed := 7.0
@export var sprint_speed := 11.5
@export var crouch_speed := 2.4
@export var ground_accel := 90.0
@export var ground_decel := 80.0
@export var air_accel := 14.0
@export var turn_speed := 30.0

@export_group("Jump")
@export var jump_height := 1.2
@export var rise_gravity_scale := 1.8
@export var fall_gravity_scale := 2.6
@export var jump_cut := 0.5             # vertical speed kept when jump is released early
@export var coyote_time := 0.12
@export var jump_buffer_time := 0.15
@export var max_fall_speed := 45.0

@export_group("Body")
@export var stand_height := 1.8
@export var crouch_height := 1.1
@export var radius := 0.32

@export_group("Roll and vault")
@export var roll_speed := 7.5
@export var roll_time := 0.7
@export var slide_decel := 8.5       # m/s² of friction in a running slide (C while running)
@export var slide_turn := 1.3        # rad/s it can be steered
@export var push_time := 1.4         # pushing an overturned car back onto its wheels
@export var step_max := 0.36            # steps and curbs up to this are walked up (stairs: one step at a time)
@export var vault_min := 0.45           # obstacle heights (above the feet) that can be vaulted
@export var vault_max := 1.4
@export var vault_max_thickness := 1.1  # thicker obstacles are climbed onto instead
@export var vault_time := 0.6
@export var landing_roll_air_time := 0.9   # land after this long in the air while moving: roll

@export_group("Ledges and ladders")
@export var grab_min := 1.25            # ledge height above the feet that can be grabbed in the air
@export var grab_max := 2.6             # (a jump lifts the feet ~1 m: ledges up to ~3.5 m above the ground)
@export var climb_max := 2.5            # ledges lower than this above the ground: climbed straight up
@export var hang_max := 3.5             # 2.5..3.5 m: grabbed, hanging first (W/Space climbs)
@export var hang_drop := 2.0            # feet this far below the ledge while hanging
@export var shimmy_speed := 1.0       # average speed along the ledge
@export var shimmy_step := 0.5         # metres per hand-over-hand step
@export var climb_up_time := 0.65
@export var ladder_speed := 2.2

@export_group("Water")
@export var water_level := 0.0
@export var has_water := true
@export var swim_depth := 1.25          # water this deep at the feet: swim
@export var float_depth := 1.38         # feet this far under the surface while swimming
@export var swim_lift := 0.45           # swimming along: the body this much higher (the swim pose lies flat: head and back at the surface)
@export var swim_speed := 2.8
@export var swim_sprint_speed := 4.4
@export var dive_speed := 2.6
@export var dive_sprint_speed := 4.0
@export var max_oxygen := 30.0          # breath, in seconds under water (on land: the lungs, used up by sprinting)
@export var sprint_breath := 20.0       # seconds of sprinting (running or swimming) on a full breath
@export var boost := 1.25               # double-tapped sprint: this much faster...
@export var boost_breath := 3.0         # ...using breath this many times as fast
@export var winded_until := 0.3         # out of breath: no sprinting until this much is back
@export var drown_damage := 10.0        # health per second once the air is gone

@export_group("Damage")
@export var fall_damage_speed := 15.0   # landing faster than this hurts (about an 11 m drop)
@export var fall_damage_per_ms := 6.0   # health per m/s above it
@export var ragdoll_fall_speed := 18.0  # landing faster than this: thrown down as a ragdoll (~6 m drop)
@export var get_up_time := 1.1          # from lying still to standing

@export_group("Melee")
@export var fight_speed := 2.4          # strafing in the stance
@export var punch_time := 0.42
const RUN_PUNCH_MIN := 1.5              # m/s: faster than this, LMB punches on the move
const RUN_PUNCH_SLOW := 0.8             # speed kept while punching on the move
@export var kick_time := 1.05          # wind-up, snap, recover
@export var dodge_speed := 8.5
@export var dodge_time := 0.5
@export var punch_damage := 8.0
@export var hook_time := 0.6            # the third hit of the combo: slower, heavier
@export var hook_damage := 20.0
@export var combo_window := 0.6         # LMB again within this after a punch: next hit of the combo
@export var kick_damage := 14.0
@export var melee_reach := 1.0
@export var melee_push := 6.0           # impulse on loose physics objects (N·s)

@export_group("Vehicles")
@export var enter_reach := 4.0          # F finds a vehicle whose door is this close
@export var bail_speed := 5.0           # getting out faster than this (m/s): jump out and tumble
@export var jack_speed := 7.0           # an NPC's car slower than this can be carjacked
@export var hit_knockdown_speed := 6.5  # hit by a car faster than this (m/s): knocked down limp
@export var hit_damage_per_ms := 4.5    # HP per m/s over Vehicle.HIT_SPEED
@export var bail_damage_per_ms := 1.0   # health per m/s above 8 m/s when bailing out
@export var bail_damage_max := 25.0

@export_group("Animation")
@export var jump_start_offset := 0.35   # skip the long crouch at the start of Jump_Start
@export var jump_start_speed := 1.8
@export var land_speed := 2.0
@export var hard_landing_time := 0.45   # air time after which the landing animation plays

var input_enabled := true
var use_device_input := true
var move_input := Vector2.ZERO      # x = right, y = forward
var sprint_input := false
var sprint_boost := false               # sprint double-tapped (and still held): even faster
var winded := false                     # out of breath: jogging until it comes back
var _sprint_was := false
var _sprint_tap := 10.0                 # time since sprint was last pressed
var walk_input := false
var jump_input := false
var crouch_input := false           # held state; crouch toggles on press
var roll_input := false
var lock_input := false             # RMB: fighting stance with fists
var attack_input := false           # LMB: punch
var use_input := false              # F: kick in the stance (enter vehicles otherwise)
var reload_input := false           # R: reload the gun
var switch_input := 0               # mouse wheel: +1 next weapon, -1 previous (consumed)

var state := State.GROUND
var crouching := false
var oxygen := 30.0
var land_can_exit := false          # read by the AnimationTree's advance expression
var weapon_holder: BoneAttachment3D
var stats: PlayerStats
var head_underwater := false        # set by the swim code, or by a vehicle sunk with us inside
var locked_on := false              # in the fighting stance
signal melee_hit(target: Object, damage: float, kind: String)
signal vehicle_entered(v: Vehicle)
signal vehicle_exited(v: Vehicle)
signal carjacked(v: Vehicle, driver: Node)
signal run_over(v: Vehicle, speed: float)

## Something the player can use with F where they stand (a teleport pad): it has prompt() ->
## String for the help box and use(player) -> bool. Set and cleared by the thing itself.
var interactable: Node = null
var _flip_scan := 0.0
var _slide_dust: CPUParticles3D
var _float_prev := NAN                  # last floating height aimed for (riding the waves)
var _float_rate := 0.0
var _swim_fx: SwimFx
var vehicle: Vehicle                # the one we're getting into, driving or getting out of
var horn_input := false
var noclip := false                 # dev menu: fly through everything (Space up, C down, Shift fast)
var noclip_speed := 20.0

var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)
var _coyote := 0.0
var _jump_buffer := 0.0
var _jump_held := false
var _crouch_held := false
var _roll_held := false
var _attack_held := false
var _use_held := false
var _attack_buffer := 0.0
var _combo := 0                     # next hit: 0 jab, 1 cross, 2 hook (GTA SA 3-hit combo)
var _combo_left := 0.0               # time left to chain the next hit
var _kick: KickLeg
var _rising_from_jump := false
var _air_time := 0.0
var _peak_y := -INF                # highest point of this time in the air (fall damage by height)
var _land_time := 0.0
var _was_on_floor := true
var _anim_tree: AnimationTree
var _playback: AnimationNodeStateMachinePlayback
var _shape: CapsuleShape3D
var _shape_node: CollisionShape3D
var _arms: ArmReach
var _t := 0.0                       # time in the current timed state
var _move := {}                     # parameters of the current move (roll, vault, climb...)
var _grab_cooldown := 0.0
var _ladder: Node3D
var _ladder_cooldown := 0.0
var _spin_yaw := 0.0
var _legs: LegPose
var _dive := 0.0                  # 0..1: head-first dive pose while falling towards deep water
var _step_offset := 0.0           # model drawn this far below the body after a step up, easing to 0
var _home: Node                     # our parent outside vehicles
var _skel: Skeleton3D
var _hips := -1
var _ragdoll: Ragdoll
var gun: Gunplay
var _reload_held := false
var _in_aim := false                # the "aim" animation state is on
var _strafe: StrafeWarp
var _run_punch := {}                # punching on the move: {t, hit, cross}
var _run_punch_next := false        # the next one is a cross
var _strafe_reverse := false
const STRAFE_MAX := 1.35            # rad: furthest the legs turn from the facing (~77°)
const STRAFE_BACK := 1.95           # rad: beyond this off the facing, walk backwards
var _swap_held := true               # Shift edge for the shoulder swap
var _aim_now := false               # aiming this physics frame (the trigger works)

@onready var model: Node3D = $Model
@onready var camera_rig: CameraRig = $CameraRig


func _ready() -> void:
	add_to_group("player")
	floor_snap_length = 0.4
	floor_max_angle = deg_to_rad(50.0)
	floor_constant_speed = true
	collision_mask |= Pedestrian.LAYER       # people block us (and we them)
	_shape_node = $CollisionShape3D
	_shape = (_shape_node.shape as CapsuleShape3D).duplicate()
	_shape_node.shape = _shape
	_set_body_height(stand_height)
	oxygen = max_oxygen
	stats = PlayerStats.new()
	stats.name = "Stats"
	add_child(stats)
	stats.died.connect(_on_died)
	gun = Gunplay.new()
	gun.name = "Gunplay"
	add_child(gun)
	gun.setup(self)
	_setup_animation()
	_setup_weapon_holder()
	_setup_arms()
	_setup_kick()
	_skel = model.find_child("Skeleton3D", true, false)
	if _skel:
		_hips = _skel.find_bone("DEF-hips")
		_ragdoll = Ragdoll.create(_skel)


func _physics_process(delta: float) -> void:
	if use_device_input:
		_read_device_input()
	if not input_enabled:
		move_input = Vector2.ZERO
		jump_input = false
		crouch_input = false
		roll_input = false
		lock_input = false
		attack_input = false
		use_input = false
		reload_input = false
		switch_input = 0
	var reload_pressed := reload_input and not _reload_held
	_reload_held = reload_input
	if switch_input != 0 and _in_aim and lock_input and stats.weapon == "sniper" and camera_rig:
		camera_rig.zoom_step(signi(switch_input))     # the sniper zooms with the wheel (no scope)
		switch_input = 0
	if switch_input != 0:
		if state in [State.GROUND, State.AIR]:
			stats.cycle_weapon(signi(switch_input))
			_attack_buffer = 0.0          # a click meant for the old weapon
			if gun:
				gun.reloading = 0.0
		switch_input = 0
	var attack_pressed := attack_input and not _attack_held
	var use_pressed := use_input and not _use_held
	_attack_held = attack_input
	_use_held = use_input
	_attack_buffer = 0.2 if attack_pressed else _attack_buffer - delta
	if state != State.PUNCH:
		_combo_left -= delta
	var jump_pressed := jump_input and not _jump_held
	var crouch_pressed := crouch_input and not _crouch_held
	var roll_pressed := roll_input and not _roll_held
	_jump_held = jump_input
	_crouch_held = crouch_input
	_roll_held = roll_input
	_grab_cooldown -= delta
	_ladder_cooldown -= delta
	_t += delta
	if noclip:
		_fly(delta)
		return

	if state == State.GROUND:
		_scan_overturned(delta)
	elif interactable is Vehicle:
		interactable = null
	match state:
		State.GROUND, State.AIR:
			if _gun_stance(delta, jump_pressed):
				pass
			elif _fight_stance(delta, jump_pressed, use_pressed):
				pass
			elif _attack_buffer > 0.0 and state == State.GROUND and is_on_floor() and not crouching \
					and not WeaponWheel.open and ((stats.weapon == "fists" and horizontal_speed() < RUN_PUNCH_MIN)
					or WeaponCatalog.is_melee_weapon(stats.weapon)):
				_start_punch(true)        # light punches without locking on (jab, cross)
			elif use_pressed and state == State.GROUND and is_instance_valid(interactable) and interactable.call("use", self):
				pass
			elif use_pressed and state == State.GROUND and _try_enter_vehicle():
				pass
			else:
				_locomotion(delta, jump_pressed, crouch_pressed, roll_pressed)
		State.PUNCH:
			_punch(delta)
		State.KICK:
			_kick_move(delta)
		State.ROLL:
			_roll(delta)
		State.SLIDE:
			_slide(delta, jump_pressed)
		State.PUSH:
			_push(delta)
		State.VAULT:
			_vault(delta)
		State.HANG:
			_hang(delta, jump_pressed, crouch_pressed)
		State.CLIMB_UP:
			_climb_up(delta)
		State.LADDER:
			_ladder_climb(delta, jump_pressed)
		State.SWIM, State.DIVE:
			_swim(delta, jump_pressed, crouch_pressed)
		State.ENTER_VEHICLE:
			_enter_vehicle(delta)
		State.DRIVE:
			_drive(delta, use_pressed)
		State.EXIT_VEHICLE:
			_exit_vehicle(delta)
		State.BAIL:
			_bail(delta)
		State.DEAD:
			_dead(delta)
		State.RAGDOLL:
			_ragdoll_update(delta)
	if state not in [State.GROUND, State.AIR]:
		_leave_aim()
	if gun:
		gun.tick(delta, attack_input and _aim_now, attack_pressed and _aim_now,
			reload_pressed and state in [State.GROUND, State.AIR])
	_aim_now = false
	_update_sprint_boost(delta)
	_update_oxygen(delta)
	_update_animation(delta)
	if camera_rig:
		camera_rig.sprinting = sprint_input and horizontal_speed() > jog_speed + 0.5 and state == State.GROUND


func _fly(delta: float) -> void:
	var b := camera_rig.camera.global_basis if camera_rig else global_basis
	var wish := b.x * move_input.x - b.z * move_input.y
	wish.y += (1.0 if jump_input else 0.0) - (1.0 if crouch_input else 0.0)
	velocity = wish.limit_length(1.0) * noclip_speed * (3.0 if sprint_input else 1.0)
	global_position += velocity * delta
	var flat := Vector3(wish.x, 0, wish.z)
	if flat.length() > 0.1:
		_face_towards(flat.normalized(), delta)
	if camera_rig:
		camera_rig.sprinting = false


## Dev menu: switch noclip on/off (collision off while flying).
func set_noclip(on: bool) -> void:
	noclip = on
	if _shape_node:
		_shape_node.disabled = on
	velocity = Vector3.ZERO
	if on:
		_set_state(State.AIR)
		_travel("air")


func _unhandled_input(event: InputEvent) -> void:
	if not use_device_input or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if event.is_action_pressed("weapon_next"):
		switch_input += 1
	elif event.is_action_pressed("weapon_prev"):
		switch_input -= 1


func _read_device_input() -> void:
	move_input = Input.get_vector("move_left", "move_right", "move_back", "move_forward")
	sprint_input = Input.is_action_pressed("sprint")
	walk_input = Input.is_action_pressed("walk")
	jump_input = Input.is_action_pressed("jump")
	crouch_input = Input.is_action_pressed("crouch")
	roll_input = Input.is_action_pressed("roll")
	var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	lock_input = captured and Input.is_action_pressed("lock_on")
	attack_input = captured and Input.is_action_pressed("attack") and not WeaponWheel.open
	use_input = Input.is_action_pressed("vehicle_enter")
	reload_input = Input.is_action_pressed("reload")
	horn_input = Input.is_action_pressed("horn")


# --------------------------------------------------------------- locomotion --

func _wish_dir() -> Vector3:
	var basis := camera_rig.yaw_basis() if camera_rig else global_basis
	var fwd := -basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var right := basis.x
	right.y = 0.0
	right = right.normalized()
	var wish := right * move_input.x + fwd * move_input.y
	if wish.length() > 1.0:
		wish = wish.normalized()
	return wish


func _locomotion(delta: float, jump_pressed: bool, crouch_pressed: bool, roll_pressed: bool) -> void:
	var on_floor := is_on_floor()
	var wish := _wish_dir()
	var hspeed := horizontal_speed()

	# crouch toggle / roll (Q) / slide (crouch while running: feet first along the ground)
	if on_floor and roll_pressed:
		_start_roll(wish if wish.length() > 0.1 else _facing())
		return
	if on_floor and crouch_pressed and hspeed > jog_speed * 0.8 and not crouching:
		_start_slide()
		return
	if crouch_pressed and on_floor:
		if crouching:
			if _can_stand():
				crouching = false
				_set_body_height(stand_height)
		else:
			crouching = true
			_set_body_height(crouch_height)

	# ladders: walk into one
	if _ladder_cooldown <= 0.0 and wish.length() > 0.3:
		var lad := _ladder_in_reach(wish)
		if lad:
			_start_ladder(lad)
			return

	# --- horizontal movement, relative to the camera ---------------------------
	var target_speed := jog_speed
	if crouching:
		target_speed = crouch_speed
	elif walk_input:
		target_speed = walk_speed
	elif sprint_input and not winded:
		target_speed = sprint_speed * (boost if sprint_boost else 1.0)
	_run_punch_tick(delta)
	if not _run_punch.is_empty():
		target_speed *= RUN_PUNCH_SLOW
	var target := wish * target_speed
	var hv := Vector2(velocity.x, velocity.z)
	var tv := Vector2(target.x, target.z)
	var rate := air_accel
	if on_floor:
		rate = ground_accel if tv.length() >= hv.length() - 0.01 else ground_decel
	hv = hv.move_toward(tv, rate * delta)
	velocity.x = hv.x
	velocity.z = hv.y

	# --- jumping, vaulting, climbing onto things ---------------------------------
	_coyote = coyote_time if on_floor else _coyote - delta
	if jump_pressed:
		_jump_buffer = jump_buffer_time
	else:
		_jump_buffer -= delta
	if _rising_from_jump and not jump_input and velocity.y > 0.0:
		velocity.y *= jump_cut    # released early: short hop
		_rising_from_jump = false
	if _jump_buffer > 0.0 and on_floor and not crouching:
		# a low obstacle ahead: vault over it or climb onto it instead of jumping
		var dir := wish if wish.length() > 0.3 else _facing()
		# running: look further ahead, the vault starts a little before the wall
		var ledge := probe_ledge(dir, vault_min, climb_max, Vector3.INF, minf(hspeed * 0.13, 1.2))
		if not ledge.is_empty():
			var lh: float = ledge.y - global_position.y
			if lh <= vault_max and not ledge.thick and ledge.has("land"):
				_jump_buffer = 0.0
				_start_vault(ledge)
				return
			if ledge.room:
				_jump_buffer = 0.0
				_start_climb_up(ledge)
				return
	if _jump_buffer > 0.0 and _coyote > 0.0:
		if crouching and _can_stand():
			crouching = false
			_set_body_height(stand_height)
		if not crouching:
			velocity.y = sqrt(2.0 * _gravity * rise_gravity_scale * jump_height)
			_jump_buffer = 0.0
			_coyote = 0.0
			on_floor = false
			_rising_from_jump = true
			_travel("jump_start")
			jumped.emit()

	# --- ledge grab in the air ---------------------------------------------------
	if not on_floor and velocity.y < 2.5 and _grab_cooldown <= 0.0 and not crouch_input:
		var dir := wish if wish.length() > 0.3 else _facing()
		var ledge := probe_ledge(dir, grab_min, grab_max)
		if not ledge.is_empty():
			# low enough (from the ground): straight up; higher: hang first
			var above: float = ledge.y - _floor_height()
			if above < climb_max and ledge.room:
				_start_climb_up(ledge)
			else:
				_start_hang(ledge)
			return

	# --- high dive: falling from high up towards deep water, go in head first, hands together
	var want_dive := 0.0
	if not on_floor and velocity.y < -3.0 and has_water and _dive_target():
		want_dive = 1.0
	_dive = move_toward(_dive, want_dive, delta * (2.2 if want_dive > 0.0 else 6.0))
	_apply_dive_pose()

	# --- gravity (stronger when falling or when jump is released: variable height) ---
	if not on_floor:
		var scale := rise_gravity_scale if velocity.y > 0.0 and _jump_held else fall_gravity_scale
		velocity.y = maxf(velocity.y - _gravity * scale * delta, -max_fall_speed)
		_air_time += delta
		_peak_y = maxf(_peak_y, global_position.y)
	else:
		_peak_y = global_position.y

	# landing speed, never more than the height fallen gives (the weapon wheel's slow motion
	# or a long frame must not make the same drop hurt more)
	var fall_speed := minf(-velocity.y, _drop_speed(_peak_y - global_position.y))
	var air_time := _air_time
	var pre_move := velocity
	move_and_slide()
	on_floor = is_on_floor()
	if on_floor and wish.length() > 0.2:
		_try_step_up(Vector3(pre_move.x, 0, pre_move.z), wish)
	_step_offset = move_toward(_step_offset, 0.0, delta * maxf(2.6, horizontal_speed() * 0.6))

	if on_floor and not _was_on_floor and fall_speed > ragdoll_fall_speed and not _in_water(0.5):
		# a tall fall: no roll saves this one, the body goes down in a heap
		_was_on_floor = true
		_air_time = 0.0
		landed.emit(fall_speed)
		_fall_damage(fall_speed)
		if state != State.DEAD:
			start_ragdoll(Vector3(velocity.x * 0.6, -fall_speed * 0.15, velocity.z * 0.6))
		return
	if on_floor and not _was_on_floor:
		if air_time > landing_roll_air_time and horizontal_speed() > jog_speed * 0.6:
			_was_on_floor = true
			_air_time = 0.0
			landed.emit(fall_speed)
			_fall_damage(fall_speed * 0.7)    # rolling out of it softens the landing
			_start_roll(Vector3(velocity.x, 0, velocity.z).normalized())
			return
		_on_landed(fall_speed)
	if on_floor:
		_air_time = 0.0
	if velocity.y <= 0.0:
		_rising_from_jump = false
	_was_on_floor = on_floor
	_set_state(State.GROUND if on_floor else State.AIR)
	_apply_dive_pose()        # (after _set_state, which zeroes the model height)

	# --- facing -------------------------------------------------------------------
	var flat := Vector2(velocity.x, velocity.z)
	if flat.length() > 0.3 and wish.length() > 0.1:
		_face_towards(wish, delta)

	if _in_water(swim_depth):
		var dived := _dive > 0.5
		var vy := velocity.y
		_start_swim()
		if dived:
			# straight in, carried down by the speed, then swimming up
			_set_state(State.DIVE)
			velocity = Vector3(velocity.x * 0.4, maxf(vy * 0.35, -7.0), velocity.z * 0.4)
			model.position = Vector3.ZERO
			model.rotation.x = -1.2
		_dive = 0.0
		_apply_dive_pose()


## Walking into a step no higher than step_max: up onto it, one step at a time. The body pops
## up, the model is drawn where it was and eases up after it (each step reads as a step).
func _try_step_up(move: Vector3, wish: Vector3) -> void:
	var blocked := false
	for i in get_slide_collision_count():
		var c := get_slide_collision(i)
		# a wall, or a low step edge (the capsule's round bottom meets it at a slant)
		var n := c.get_normal()
		if n.y < 0.7 and n.y > -0.3 and Vector3(n.x, 0, n.z).normalized().dot(wish.normalized()) < -0.3:
			blocked = true
			break
	if not blocked:
		return
	var dir := wish.normalized()
	var gt := global_transform
	var up := Vector3.UP * (step_max + 0.02)
	if test_move(gt, up):
		return
	var raised := gt.translated(up)
	var fwd := dir * maxf(0.12, move.length() * get_physics_process_delta_time() + 0.05)
	if test_move(raised, fwd):
		return
	var ahead := raised.translated(fwd)
	var col := KinematicCollision3D.new()
	if not test_move(ahead, -up, col) or col.get_normal().y < 0.7:
		return
	var land := ahead.origin + col.get_travel()
	var rise := land.y - gt.origin.y
	if rise < 0.04 or rise > step_max + 0.01:
		return
	global_position = land + Vector3.UP * 0.01
	_step_offset -= rise
	velocity.y = 0.0


## Deep water below and high enough above it to dive into.
func _dive_target() -> bool:
	var space := get_world_3d().direct_space_state
	var r := _ray(space, global_position, global_position + Vector3.DOWN * 80.0)
	var bottom: float = r.position.y if not r.is_empty() else -80.0
	return global_position.y - water_level > 3.0 and water_level - bottom > 2.5


func _apply_dive_pose() -> void:
	if _legs and state in [State.AIR, State.GROUND]:
		_legs.amount = _dive
		_legs.mirror = false
		_legs.together = 1.0
		_legs.thigh = Vector3(0, -1, 0.06)
		_legs.shin = Vector3(0, -1, 0.1)
	if state not in [State.AIR, State.GROUND]:
		return
	# head first: tip forward about the hips as the dive builds up (straight down at the end)
	var e := _dive * _dive * (3.0 - 2.0 * _dive)
	var pitch := -2.6 * e
	model.rotation.x = pitch
	var off := Vector3(0, 1.0, 0) - Basis(Vector3.RIGHT, pitch) * Vector3(0, 1.0, 0)
	model.position = Basis(Vector3.UP, model.rotation.y) * off + Vector3(0, _step_offset, 0)


func _on_landed(fall_speed: float) -> void:
	_dive = 0.0
	model.rotation.x = 0.0
	model.position = Vector3.ZERO
	if _legs:
		_legs.amount = 0.0
	landed.emit(fall_speed)
	_fall_damage(fall_speed)
	if crouching:
		_travel("crouch")
	elif _air_time > hard_landing_time:
		_land_time = 0.0
		land_can_exit = false
		_travel("land")
	else:
		_travel("move")


# --------------------------------------------------------------------- roll --

## Speed after falling `drop` metres under the falling gravity (capped like the fall itself).
func _drop_speed(drop: float) -> float:
	return minf(sqrt(2.0 * _gravity * fall_gravity_scale * maxf(drop, 0.0)) + 1.0, max_fall_speed)


func _fall_damage(fall_speed: float) -> void:
	if fall_speed > fall_damage_speed and not _in_water(0.5):
		stats.damage((fall_speed - fall_damage_speed) * fall_damage_per_ms, "fall")


func _start_roll(dir: Vector3) -> void:
	dir.y = 0.0
	dir = dir.normalized() if dir.length() > 0.01 else _facing()
	_move = {"dir": dir}
	model.rotation.y = atan2(-dir.x, -dir.z)
	_set_body_height(crouch_height)
	_set_state(State.ROLL)
	_travel("roll")
	if _anim_tree:
		var roll_len: float = _anim_tree.get_meta("roll_len", roll_time)
		_anim_tree.set("parameters/roll/speed/scale", roll_len / roll_time)


func _roll(delta: float) -> void:
	var dir: Vector3 = _move.dir
	var length: float = _move.get("time", roll_time)
	var speed: float = _move.get("speed", roll_speed)
	var k := 1.0 - smoothstep(0.6, 1.0, _t / length)
	velocity.x = dir.x * speed * maxf(k, 0.35)
	velocity.z = dir.z * speed * maxf(k, 0.35)
	if not is_on_floor():
		velocity.y = maxf(velocity.y - _gravity * fall_gravity_scale * delta, -max_fall_speed)
	move_and_slide()
	if _t >= length:
		# stay crouched if there's no room to stand (rolled under something)
		crouching = not _can_stand()
		_set_body_height(crouch_height if crouching else stand_height)
		_set_state(State.GROUND if is_on_floor() else State.AIR)
		_travel("crouch" if crouching else "move")


# -------------------------------------------------------------------- slide --

## Crouch while running: drop into a slide, feet first, leaning back, sand flying; it carries
## the run's speed and dies away with the friction (steerable a little). Ends crouched under
## something low, standing otherwise; a jump or running off an edge ends it early.
func _start_slide() -> void:
	var h := Vector3(velocity.x, 0, velocity.z)
	var dir := h.normalized() if h.length() > 0.5 else _facing()
	_move = {"dir": dir, "speed": maxf(h.length() * 1.08, jog_speed), "air": 0.0}
	model.rotation.y = atan2(-dir.x, -dir.z)
	_set_body_height(crouch_height)
	_set_state(State.SLIDE)
	_travel("slide")
	if _slide_dust == null:
		_slide_dust = Fx.particles("dust", 16, 0.9, Vector2(0.35, 0.8))
		_slide_dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		_slide_dust.emission_sphere_radius = 0.2
		_slide_dust.direction = Vector3.UP
		_slide_dust.spread = 40.0
		_slide_dust.initial_velocity_min = 0.6
		_slide_dust.initial_velocity_max = 1.8
		_slide_dust.gravity = Vector3(0, 0.4, 0)
		_slide_dust.damping_min = 1.5
		_slide_dust.damping_max = 3.0
		_slide_dust.color_ramp = Fx.smoke_ramp(0.0, 0.5)
		_slide_dust.color = Color(0.92, 0.82, 0.66)
		add_child(_slide_dust)
		_slide_dust.position = Vector3(0, 0.1, -0.4)
	_slide_dust.emitting = true


func _slide(delta: float, jump_pressed: bool) -> void:
	var dir: Vector3 = _move.dir
	var speed: float = _move.speed
	speed = move_toward(speed, 0.0, slide_decel * delta)
	_move.speed = speed
	# a little steering towards where the keys point
	var wish := _wish_dir()
	if wish.length() > 0.3:
		var a := dir.signed_angle_to(Vector3(wish.x, 0, wish.z).normalized(), Vector3.UP)
		dir = dir.rotated(Vector3.UP, clampf(a, -slide_turn * delta, slide_turn * delta))
		_move.dir = dir
		model.rotation.y = atan2(-dir.x, -dir.z)
	velocity.x = dir.x * speed
	velocity.z = dir.z * speed
	if is_on_floor():
		velocity.y = -1.0
		_move.air = 0.0
	else:
		velocity.y = maxf(velocity.y - _gravity * fall_gravity_scale * delta, -max_fall_speed)
		_move.air = float(_move.air) + delta
	move_and_slide()
	# leaning back, hips low (eased in and out)
	var lean := smoothstep(0.0, 0.15, _t) * smoothstep(0.0, 0.25, speed / maxf(1.0, jog_speed))
	model.rotation.x = 0.5 * lean        # positive: the chest goes back (the model faces -Z)
	model.position.y = -0.4 * lean       # the seat of the sitting pose down on the ground
	if _slide_dust:
		_slide_dust.emitting = is_on_floor() and speed > 3.0
	var done := speed < crouch_speed * 1.1 or _t > 2.0
	if float(_move.air) > 0.2 or (jump_pressed and _can_stand()) or done:
		model.rotation.x = 0.0
		model.position.y = 0.0
		if _slide_dust:
			_slide_dust.emitting = false
		crouching = not _can_stand()
		_set_body_height(crouch_height if crouching else stand_height)
		if float(_move.air) > 0.2:
			_set_state(State.AIR)
			_travel("air")
			return
		_set_state(State.GROUND)
		_travel("crouch" if crouching else "move")
		if jump_pressed and not crouching:
			velocity.y = sqrt(2.0 * _gravity * rise_gravity_scale * jump_height)
			_set_state(State.AIR)
			_travel("jump_start")


# --------------------------------------------------------------- flip a car --

## Next to a car lying on its side or roof (and stopped): it offers "Press F to flip ..." (the
## Vehicle is the interactable), and F pushes it back over onto its wheels.
func _scan_overturned(delta: float) -> void:
	_flip_scan -= delta
	if _flip_scan > 0.0:
		return
	_flip_scan = 0.2
	if interactable != null and not (interactable is Vehicle):
		return
	var best: Vehicle = null
	var bd := 4.2
	var upright := INF        # an upright car closer than the overturned one: F gets in it instead
	for n in get_tree().get_nodes_in_group("vehicles"):
		var v := n as Vehicle
		if v == null:
			continue
		var d := v.global_position.distance_to(global_position)
		if v.is_overturned():
			if d < bd:
				bd = d
				best = v
		elif v.global_basis.y.y > 0.3 and not v.is_wrecked():
			upright = minf(upright, d)
	interactable = best if best and bd < upright else null


## Vehicle.use(): lean into it and push (the car does the turning, Vehicle.flip_upright).
func start_push(v: Vehicle) -> void:
	var to := v.global_position - global_position
	to.y = 0.0
	if to.length() > 0.01:
		model.rotation.y = atan2(-to.x, -to.z)
	velocity = Vector3.ZERO
	_move = {"car": v}
	_set_state(State.PUSH)
	_travel("push")


func _push(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 20.0 * delta)
	velocity.z = move_toward(velocity.z, 0.0, 20.0 * delta)
	if not is_on_floor():
		velocity.y = maxf(velocity.y - _gravity * fall_gravity_scale * delta, -max_fall_speed)
	move_and_slide()
	if _t >= push_time:
		_set_state(State.GROUND)
		_travel("move")


# -------------------------------------------------------------------- vault --

## Speed vault: both hands go down on the wall top, the body tips onto them and both legs
## swing over together to one side, then a step down on the far side.
func _start_vault(ledge: Dictionary) -> void:
	var n: Vector3 = ledge.normal
	var top: Vector3 = ledge.point - n * (ledge.thickness * 0.5)
	# the feet (body origin) pass below the wall top: the legs go over sideways, tucked up at
	# hip height, while the hands press on the top
	top.y = ledge.y - 0.45
	var along := n.cross(Vector3.UP).normalized()
	var hand: Vector3 = ledge.point - n * minf(0.12, ledge.thickness * 0.4)
	hand.y = ledge.y + 0.03
	_move = {"from": global_position, "top": top, "to": ledge.land, "yaw": atan2(n.x, n.z),
		"grips": [hand + along * 0.24, hand - along * 0.04]}
	velocity = Vector3.ZERO
	_spin_yaw = atan2(n.x, n.z)
	model.rotation.y = _spin_yaw
	_set_state(State.VAULT)
	_travel("air")


func _vault(_delta: float) -> void:
	var t := clampf(_t / vault_time, 0.0, 1.0)
	var a: Vector3 = _move.from
	var b: Vector3 = _move.top
	var c: Vector3 = _move.to
	# quadratic bezier over the wall; the top control point is raised so the curve clears it
	var ctrl := b * 2.0 - (a + c) * 0.5
	var p := a.lerp(ctrl, t).lerp(ctrl.lerp(c, t), t)
	global_position = p
	# tip sideways onto the hands (head to the right, legs swing over on the left), about the hips
	var over := sin(PI * smoothstep(0.05, 0.9, t))
	var roll := -0.55 * over
	model.rotation = Vector3(-0.25 * over, _spin_yaw, roll)
	model.position = Vector3(0, 1.0, 0) - Basis.from_euler(Vector3(-0.25 * over, 0.0, roll)) * Vector3(0, 1.0, 0)
	model.position = Basis(Vector3.UP, _spin_yaw) * model.position
	if _legs:
		_legs.amount = over
		_legs.mirror = false
		_legs.together = 1.0
		_legs.thigh = Vector3(-0.75, 0.05, -0.65)
		_legs.shin = Vector3(-0.85, -0.25, -0.3)
	if t >= 1.0:
		model.rotation = Vector3(0, _spin_yaw, 0)
		model.position = Vector3.ZERO
		if _legs:
			_legs.amount = 0.0
		var dir: Vector3 = (c - a)
		dir.y = 0.0
		dir = dir.normalized()
		velocity = dir * jog_speed * 0.8
		_set_state(State.AIR)
		_air_time = 0.0
		_travel("move")


# ------------------------------------------------------------ ledges / hang --

## Look for a ledge in front (horizontal `dir`): a wall within reach whose top is between
## lo and hi metres above the feet. Returns {} or {point (on the wall, at ledge height),
## normal (out of the wall), y (ledge top), thick, thickness, land (for vaults), room (space
## to stand on top)}.
func probe_ledge(dir: Vector3, lo: float, hi: float, from := Vector3.INF, extra_reach := 0.0) -> Dictionary:
	var space := get_world_3d().direct_space_state
	var base := global_position if from == Vector3.INF else from
	dir.y = 0.0
	if dir.length() < 0.01:
		return {}
	dir = dir.normalized()
	var reach := radius + 0.65 + extra_reach
	var wall := {}
	for h: float in [lo * 0.5 + 0.15, minf(lo + 0.1, hi), (lo + hi) * 0.5]:
		var r := _ray(space, base + Vector3(0, h, 0), base + Vector3(0, h, 0) + dir * reach)
		if not r.is_empty() and absf(r.normal.y) < 0.35:
			wall = r
			break
	if wall.is_empty():
		return {}
	var n: Vector3 = wall.normal
	n.y = 0.0
	n = n.normalized()
	if n.dot(dir) > 0.0:
		n = -n          # a two-sided face hit from behind reports the other side's normal
	# top of the wall: cast down just behind the wall face
	var inside: Vector3 = wall.position - n * 0.18
	var top := _ray(space, Vector3(inside.x, base.y + hi + 0.4, inside.z), Vector3(inside.x, base.y + lo - 0.05, inside.z))
	if top.is_empty() or top.normal.y < 0.7:
		return {}
	var ly: float = top.position.y
	if ly - base.y < lo or ly - base.y > hi:
		return {}
	# nothing right above the ledge (hands and head need room)
	if not _ray(space, Vector3(inside.x, ly + 0.05, inside.z), Vector3(inside.x, ly + 1.0, inside.z)).is_empty():
		return {}
	# how thick is it? look for the far side
	var thickness := 3.0
	for d: float in [0.3, 0.5, 0.7, 0.9, 1.1, 1.4]:
		var q: Vector3 = wall.position - n * d
		var s := _ray(space, Vector3(q.x, ly + 0.3, q.z), Vector3(q.x, ly - 0.25, q.z))
		if s.is_empty():
			thickness = d
			break
	var out := {"point": Vector3(wall.position.x, ly, wall.position.z), "normal": n, "y": ly,
		"thickness": thickness, "thick": thickness > vault_max_thickness}
	if not out.thick:
		# landing spot on the far side
		var lp: Vector3 = wall.position - n * (thickness + radius + 0.5)
		var land := _ray(space, Vector3(lp.x, ly + 0.3, lp.z), Vector3(lp.x, base.y - 4.0, lp.z))
		if not land.is_empty() and land.normal.y > 0.7 and _fits(land.position, stand_height):
			out.land = land.position
	var stand: Vector3 = Vector3(wall.position.x, ly, wall.position.z) - n * (radius + 0.25)
	out.room = _fits(stand, crouch_height)
	out.stand = stand
	return out


func _start_hang(ledge: Dictionary) -> void:
	_move = {"normal": ledge.normal, "y": ledge.y, "point": ledge.point}
	velocity = Vector3.ZERO
	_place_hanging()
	_set_state(State.HANG)
	_travel("hang")


func _place_hanging() -> void:
	var n: Vector3 = _move.normal
	var p: Vector3 = _move.point + n * (radius + 0.06)
	p.y = _move.y - hang_drop
	global_position = p
	model.rotation.y = atan2(n.x, n.z)


func _hang(delta: float, jump_pressed: bool, crouch_pressed: bool) -> void:
	velocity = Vector3.ZERO
	var n: Vector3 = _move.normal
	var forward_in := move_input.y
	if jump_pressed and move_input.y < -0.5:
		# kick off the wall backwards
		velocity = n * 4.0 + Vector3.UP * 4.5
		_grab_cooldown = 0.5
		_set_state(State.AIR)
		_travel("air")
		return
	if jump_pressed or forward_in > 0.5:
		var ledge := probe_ledge(-n, hang_drop - 0.3, hang_drop + 0.3)
		if not ledge.is_empty() and ledge.room:
			_start_climb_up(ledge)
			return
	if crouch_pressed or forward_in < -0.5:
		_grab_cooldown = 0.45
		global_position += n * 0.15
		_set_state(State.AIR)
		_travel("air")
		return
	# shimmy along the ledge, hand over hand: one cycle = lead hand reaches out (first third),
	# body follows (middle third, the only part that moves), trailing hand catches up (last
	# third). The cycle runs while A/D is held and always finishes the step it started.
	var tangent := Vector3.UP.cross(n).normalized()    # to the character's right when facing the wall
	var phase: float = _move.get("phase", 0.0)
	var dir: float = _move.get("dir", 0.0)
	if phase <= 0.0:
		dir = signf(move_input.x) if absf(move_input.x) > 0.2 else 0.0
	var step := 0.0
	if dir != 0.0:
		var rate := shimmy_speed / shimmy_step
		var p0 := phase
		phase += rate * delta
		# body motion: the middle third of the cycle covers the whole step
		var moved := clampf((minf(phase, 1.0) - 1.0 / 3.0) * 3.0, 0.0, 1.0) - clampf((p0 - 1.0 / 3.0) * 3.0, 0.0, 1.0)
		step = moved * shimmy_step
		if phase >= 1.0:
			phase = 0.0
			if absf(move_input.x) > 0.2 and signf(move_input.x) == dir:
				phase = 0.001      # keep going without a pause
			else:
				dir = 0.0
	_move.phase = phase
	_move.dir = dir
	var side := dir
	if step > 0.0:
		var cand: Vector3 = _move.point + tangent * dir * step
		var probe_from := cand + n * (radius + 0.06)
		probe_from.y = _move.y - hang_drop
		var ledge := probe_ledge(-n, hang_drop - 0.4, hang_drop + 0.4, probe_from)
		if not ledge.is_empty() and ledge.normal.dot(n) > 0.8:
			_move.point = ledge.point
			_move.y = ledge.y
			_move.normal = ledge.normal
			_place_hanging()
		else:            # end of the ledge: stop the step
			_move.phase = 0.0
			_move.dir = 0.0
	_move.shimmy = side
	# pull up a little while the body moves, sway towards the lead hand
	var ph: float = _move.phase
	var lift := sin(clampf((ph - 1.0 / 3.0) * 3.0, 0.0, 1.0) * PI) * 0.06 if ph > 0.0 else 0.0
	model.position.y = lift
	model.rotation.z = -_move.dir * sin(ph * PI) * 0.08


func _start_climb_up(ledge: Dictionary) -> void:
	_move = {"from": global_position, "normal": ledge.normal, "y": ledge.y, "stand": ledge.stand,
		# taller climbs take longer (hand over hand up the wall)
		"dur": climb_up_time * clampf((float(ledge.y) - global_position.y) / 1.4, 1.0, 1.9)}
	# both hands planted on the ledge, arms open (hands ~0.65 m apart, wider than the shoulders):
	# the body pushes up between them
	# (two-bone IK), instead of the arms just reaching up into the air
	var lp: Variant = ledge.get("point")
	if lp is Vector3:
		var n: Vector3 = ledge.normal
		var side := n.cross(Vector3.UP).normalized()
		var g: Vector3 = (lp as Vector3) - n * 0.07 + Vector3.UP * 0.03
		# side = the climber's left (they face -n): grips are [left hand, right hand]
		_move.grips = [g + side * 0.32, g - side * 0.32]
	velocity = Vector3.ZERO
	model.rotation.y = atan2(ledge.normal.x, ledge.normal.z)
	_set_state(State.CLIMB_UP)
	_travel("climb")


func _climb_up(_delta: float) -> void:
	var t := clampf(_t / float(_move.get("dur", climb_up_time)), 0.0, 1.0)
	var a: Vector3 = _move.from
	var top: Vector3 = Vector3(a.x, _move.y + 0.05, a.z)
	var stand: Vector3 = _move.stand + Vector3(0, 0.05, 0)
	if t < 0.6:
		var k := t / 0.6
		global_position = a.lerp(top, k * k * (3.0 - 2.0 * k))
	else:
		var k := (t - 0.6) / 0.4
		global_position = top.lerp(stand, k)
	if t >= 1.0:
		crouching = not _fits(global_position, stand_height)
		_set_body_height(crouch_height if crouching else stand_height)
		velocity = Vector3.ZERO
		_set_state(State.GROUND)
		_travel("crouch" if crouching else "move")


# ------------------------------------------------------------------ ladders --

## A ladder is any node in the "ladder" group with metadata bottom/top (Vector3, the foot and
## top of the rungs) and normal (Vector3, pointing away from the wall).
func _ladder_in_reach(wish: Vector3) -> Node3D:
	for lad in get_tree().get_nodes_in_group("ladder"):
		var b: Vector3 = lad.get_meta("bottom")
		var t: Vector3 = lad.get_meta("top")
		var n: Vector3 = lad.get_meta("normal")
		var p := global_position
		if p.y < b.y - 0.6 or p.y > t.y - 0.5:
			continue
		var d := Vector2(p.x - b.x, p.z - b.z)
		if d.length() > 0.9 or wish.dot(-n) < 0.5:
			continue
		return lad as Node3D
	return null


func _start_ladder(lad: Node3D) -> void:
	_ladder = lad
	velocity = Vector3.ZERO
	crouching = false
	_set_body_height(stand_height)
	var n: Vector3 = lad.get_meta("normal")
	model.rotation.y = atan2(n.x, n.z)
	_set_state(State.LADDER)
	_travel("ladder")


func _ladder_climb(delta: float, jump_pressed: bool) -> void:
	var b: Vector3 = _ladder.get_meta("bottom")
	var top: Vector3 = _ladder.get_meta("top")
	var n: Vector3 = _ladder.get_meta("normal")
	var p := global_position
	if jump_pressed:
		velocity = n * 3.5 + Vector3.UP * 3.0
		_ladder_cooldown = 0.6
		_set_state(State.AIR)
		_travel("air")
		return
	var climb := move_input.y * ladder_speed
	p.y += climb * delta
	var snap := Vector3(b.x, 0, b.z) + n * (radius + 0.12)
	p.x = snap.x
	p.z = snap.z
	_move.climb = climb
	if p.y <= b.y and climb < 0.0:
		p.y = b.y
		global_position = p
		_ladder_cooldown = 0.6
		_set_state(State.GROUND)
		_travel("move")
		return
	if p.y >= top.y - hang_drop + 0.2 and climb > 0.0:
		var stand: Vector3 = top - n * (radius + 0.35)
		global_position = p
		_start_climb_up({"normal": n, "y": top.y, "stand": stand})
		return
	global_position = p


# -------------------------------------------------------------------- water --

func _in_water(depth: float) -> bool:
	return has_water and water_level - global_position.y > depth


func _start_swim() -> void:
	crouching = false
	_set_body_height(stand_height)
	_rising_from_jump = false
	velocity.y = maxf(velocity.y, -3.0)
	_float_prev = NAN
	_set_state(State.SWIM)
	_travel("swim")


## In the water after leaving a vehicle (or bailing into the sea): below the surface we stay
## under, diving (swim up with Space), instead of popping up like a cork.
func _start_water_exit() -> void:
	_start_swim()
	if global_position.y < water_level - float_depth - 0.5:
		_set_state(State.DIVE)
		velocity = Vector3(velocity.x, 0.0, velocity.z) * 0.3


func _swim(delta: float, jump_pressed: bool, crouch_pressed: bool) -> void:
	var wish := _wish_dir()
	var diving := state == State.DIVE
	# ride the swell: the sea's surface right here (the shader's waves, on the same clock)
	var wave := SeaWaves.offset(Vector2(global_position.x, global_position.z), water_level - _floor_height())
	var surface_y := water_level + wave - float_depth
	if not diving:
		# climb out onto a quay / jetty edge
		if (jump_pressed or move_input.y > 0.5) and (wish.length() > 0.3 or jump_pressed):
			var dir := wish if wish.length() > 0.3 else _facing()
			# low edges (quays, a boat's side): pull straight out; Space also kicks up out of the
			# water to grab higher ones (jetty decks) and hang from them
			var hi := float_depth + (3.3 if jump_pressed else 2.4)
			var ledge := probe_ledge(dir, 0.5, hi)
			if not ledge.is_empty() and ledge.y > water_level - 0.2:
				if ledge.y - water_level < 1.1 and ledge.room:
					_start_climb_up(ledge)
					return
				if jump_pressed:
					_start_hang(ledge)
					return
		if crouch_pressed and water_level - _floor_height() > 2.0:
			_set_state(State.DIVE)
			_travel("swim")
			velocity.y = -2.5
			return
		var speed := swim_sprint_speed * (boost if sprint_boost else 1.0) if sprint_input and not winded else swim_speed
		var hv := Vector2(velocity.x, velocity.z).move_toward(Vector2(wish.x, wish.z) * speed, 6.0 * delta)
		velocity.x = hv.x
		velocity.z = hv.y
		# buoyancy: spring to the floating height (on the waves; higher while swimming along, the
		# body flat), damped relative to the swell, which it follows exactly once settled
		var hs := Vector2(velocity.x, velocity.z).length()
		var tgt := surface_y + swim_lift * clampf(hs / swim_speed, 0.0, 1.0)
		var rate := 0.0 if is_nan(_float_prev) else (tgt - _float_prev) / delta
		if is_nan(_float_prev):
			_float_rate = 0.0
		velocity.y += ((tgt - global_position.y) * 12.0 - (velocity.y - rate) * 5.0) * delta + (rate - _float_rate)
		_float_prev = tgt
		_float_rate = rate
	else:
		var cam_basis := camera_rig.camera.global_basis if camera_rig else global_basis
		var dir := cam_basis * Vector3(move_input.x, 0, -move_input.y)
		if dir.length() > 1.0:
			dir = dir.normalized()
		if jump_input:
			dir.y += 1.0
		if crouch_input:
			dir.y -= 1.0
		if oxygen <= 0.0:
			dir = Vector3.UP     # out of breath: straight up
		var speed := dive_sprint_speed * (boost if sprint_boost else 1.0) if sprint_input and not winded else dive_speed
		velocity = velocity.move_toward(dir.normalized() * speed if dir.length() > 0.05 else Vector3.ZERO, 5.0 * delta)
		if global_position.y > surface_y - 0.05 and velocity.y >= -0.1:
			_set_state(State.SWIM)
	move_and_slide()
	if diving:
		global_position.y = minf(global_position.y, surface_y)
	var flat := Vector3(velocity.x, 0, velocity.z)
	if flat.length() > 0.3:
		_face_towards(flat.normalized(), delta)
	# pitch the body when diving
	var pitch := 0.0
	if diving and velocity.length() > 0.3:
		pitch = clampf(atan2(velocity.y, Vector2(velocity.x, velocity.z).length()), -1.2, 1.2) * 0.8
	model.rotation.x = lerp_angle(model.rotation.x, pitch, 1.0 - exp(-6.0 * delta))
	# back on our feet in shallow water
	if not diving and not _in_water(swim_depth - 0.15) and is_on_floor():
		model.rotation.x = 0.0
		_set_state(State.GROUND)
		_travel("move")


func _floor_height() -> float:
	var r := _ray(get_world_3d().direct_space_state, global_position + Vector3.UP * 0.5, global_position + Vector3.DOWN * 30.0)
	return r.position.y if not r.is_empty() else global_position.y - 30.0


## Double-tap sprint (press, release, press again within 0.3 s) and hold: the boost.
func _update_sprint_boost(delta: float) -> void:
	_sprint_tap += delta
	if sprint_input and not _sprint_was:
		sprint_boost = _sprint_tap < 0.3
		_sprint_tap = 0.0
	if not sprint_input or winded:
		sprint_boost = false
	_sprint_was = sprint_input


## How hard the player is working (breath used, in multiples of a plain sprint): 0 at rest.
func exertion() -> float:
	if not sprint_input or winded:
		return 0.0
	var hs := horizontal_speed()
	var hard := (state == State.GROUND and hs > jog_speed + 0.5) \
		or (state == State.SWIM and hs > swim_speed + 0.2) \
		or (state == State.DIVE and velocity.length() > dive_speed + 0.2)
	if not hard:
		return 0.0
	return boost_breath if sprint_boost else 1.0


## One breath for the lungs and the O2: sprinting on land or in the water uses it, holding it
## under water uses it (faster when sprinting), and it comes back at rest, above water. At 0
## under water the player drowns; at 0 on land they are winded (no sprinting for a while).
func _update_oxygen(delta: float) -> void:
	var under := head_underwater or state == State.DIVE
	var work := exertion() * max_oxygen / sprint_breath
	if under and state != State.DEAD:
		oxygen = maxf(0.0, oxygen - delta * (1.0 + work * 0.5))
		if oxygen <= 0.0:
			stats.damage(drown_damage * delta, "drown")
	elif work > 0.0:
		oxygen = maxf(0.0, oxygen - delta * work)
	else:
		# back quickest standing or walking, slower on the move
		var rest := horizontal_speed() < walk_speed + 0.5 and state in [State.GROUND, State.SWIM, State.DRIVE]
		oxygen = minf(max_oxygen, oxygen + delta * (4.0 if rest else 2.5))
	if oxygen <= 0.01 and not under:
		winded = true
	elif oxygen >= max_oxygen * winded_until:
		winded = false
	# level the body again out of the water (not mid high dive or mid vault, which pitch it)
	if state not in [State.DIVE, State.SWIM, State.DEAD, State.BAIL, State.ENTER_VEHICLE, State.DRIVE, State.EXIT_VEHICLE, State.VAULT] \
			and _dive <= 0.0:
		model.rotation.x = 0.0


## True while the O2 bar should show (GTA: only in the water, or in a sinking car).
func needs_air_bar() -> bool:
	return state in [State.SWIM, State.DIVE] or head_underwater or oxygen < max_oxygen - 0.05


## The breath bar shows the O2 (in the water, or a sinking car) rather than the lungs.
func breath_in_water() -> bool:
	return state in [State.SWIM, State.DIVE] or head_underwater


# --------------------------------------------------------------------- guns --

## Holding a gun: RMB aims (the over-the-shoulder camera, walk only, the body turned with the
## camera), LMB alone fires from the hip and keeps the gun up for a moment. Returns false when
## not aiming (normal locomotion; Space still jumps out of it).
func _gun_stance(delta: float, jump_pressed: bool) -> bool:
	if gun == null or not gun.is_armed():
		_leave_aim()
		return false
	var want := lock_input or attack_input or gun.aim_hold > 0.0
	if not want or jump_pressed or not is_on_floor() or state != State.GROUND:
		_leave_aim()
		return false
	if crouching and _can_stand():
		crouching = false
		_set_body_height(stand_height)
	gun.aiming = lock_input
	if camera_rig:
		camera_rig.aiming = lock_input
		if lock_input and sprint_input and not _swap_held:
			camera_rig.swap_shoulder()               # Shift: aim over the other shoulder
	_swap_held = sprint_input
	# zoomed right in with the sniper the shoulder and the gun would fill the view: hide them
	model.visible = not (camera_rig and camera_rig.zoom_fov > 0.0 and camera_rig.zoom_fov < 30.0)
	if not _in_aim:
		_in_aim = true
		_travel("aim")
	var wish := _wish_dir()
	var walk := float(WeaponCatalog.get_spec(stats.weapon).get("walk", fight_speed))
	var hv := Vector2(velocity.x, velocity.z).move_toward(Vector2(wish.x, wish.z) * walk, ground_accel * delta)
	velocity.x = hv.x
	velocity.z = hv.y
	velocity.y = -1.0
	move_and_slide()
	var cam_fwd := -camera_rig.yaw_basis().z if camera_rig else _facing()
	_face_towards(cam_fwd, delta * 2.4)
	_aim_now = true
	return true


func _leave_aim() -> void:
	_swap_held = true              # Shift held when aiming starts doesn't swap
	model.visible = true
	if gun:
		gun.aiming = false
	if camera_rig:
		camera_rig.aiming = false
	if _in_aim:
		_in_aim = false
		if _anim_tree:            # a reload clip left half-played would resume on the next aim
			_anim_tree.set("parameters/aim/reload/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_ABORT)
			_anim_tree.set("parameters/aim/throw/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_ABORT)
		if state == State.GROUND:
			_travel("crouch" if crouching else "move")


## Called by Gunplay on a throw: the cross punch's arm swing over the aim pose.
func _gun_throw_anim() -> void:
	if _anim_tree == null:
		return
	_anim_tree.set("parameters/aim/throw/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)


## Called by Gunplay when a reload starts: the clip plays over the aim pose.
func _gun_reload_anim(duration: float) -> void:
	if _anim_tree == null:
		return
	_reload_clip("aim" if _in_aim else "move", duration)


func _reload_clip(st: String, duration: float) -> void:
	_anim_tree.set("parameters/%s/reload_clip/speed/scale" % st, 1.6667 / maxf(0.3, duration))
	_anim_tree.set("parameters/%s/reload/request" % st, AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)


# -------------------------------------------------------------------- melee --

## The fighting stance (hold RMB with fists): face where the camera looks, strafe slowly,
## LMB punch, F kick, Space dodge. Returns false when not in the stance (normal locomotion).
func _fight_stance(delta: float, jump_pressed: bool, use_pressed: bool) -> bool:
	var can := lock_input and stats.weapon == "fists" and is_on_floor() and not crouching and state == State.GROUND
	if not can:
		if locked_on:
			locked_on = false
			_travel("move")
		return false
	if not locked_on:
		locked_on = true
		_travel("fight")
	var wish := _wish_dir()
	var hv := Vector2(velocity.x, velocity.z).move_toward(Vector2(wish.x, wish.z) * fight_speed, ground_accel * delta)
	velocity.x = hv.x
	velocity.z = hv.y
	velocity.y = -1.0
	move_and_slide()
	var cam_fwd := -camera_rig.yaw_basis().z if camera_rig else _facing()
	_face_towards(cam_fwd, delta)
	if jump_pressed:
		_dodge(wish if wish.length() > 0.2 else -cam_fwd)
	elif _attack_buffer > 0.0:
		_start_punch()
	elif use_pressed:
		_start_kick()
	return true


## GTA SA fists: LMB, LMB, LMB = jab, cross, then a big hook that knocks people down. Wait
## too long between presses and it starts over at the jab.
## `free`: thrown without the stance (LMB alone): only the light punches, jab and cross
## alternating; the knockdown hook needs the lock-on.
## Punching on the move (Vice City): LMB while running throws a jab, then a cross, over the
## upper body without stopping; the hit lands in front a little before halfway.
func _run_punch_tick(delta: float) -> void:
	if _run_punch.is_empty():
		if _attack_buffer > 0.0 and stats.weapon == "fists" and is_on_floor() and not crouching \
				and not WeaponWheel.open and horizontal_speed() >= RUN_PUNCH_MIN and _anim_tree:
			_attack_buffer = 0.0
			var cross := _run_punch_next
			_run_punch_next = not _run_punch_next
			_run_punch = {"t": 0.0, "hit": false, "cross": cross}
			var nm := "run_punch_cross" if cross else "run_punch_jab"
			var clip_len := 1.0 if cross else 0.8333
			_anim_tree.set("parameters/move/%s_clip/speed/scale" % nm, clip_len / punch_time)
			_anim_tree.set("parameters/move/%s/request" % nm, AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)
		return
	_run_punch.t += delta
	if not _run_punch.hit and _run_punch.t > punch_time * 0.45:
		_run_punch.hit = true
		_melee_strike(1.35, punch_damage, "punch")
	if _run_punch.t >= punch_time:
		_run_punch = {}


## Seconds a nightstick swing takes (its `rate`).
func swing_time() -> float:
	return float(WeaponCatalog.get_spec("nightstick").get("rate", 0.55))


func _start_punch(free := false) -> void:
	_attack_buffer = 0.0
	if WeaponCatalog.is_melee_weapon(stats.weapon):
		# a nightstick swing, overarm, rooted for its length
		_move = {"hit": false, "combo": 0, "swing": true}
		_set_state(State.PUNCH)
		_travel("swing")
		return
	if _combo_left <= 0.0 or (free and _combo == 2):
		_combo = 0
	_move = {"hit": false, "combo": _combo}
	_set_state(State.PUNCH)
	_travel(["jab", "cross", "hook"][_combo])
	_combo = (_combo + 1) % 3


func _punch(delta: float) -> void:
	if _move.get("swing", false):
		var spec := WeaponCatalog.get_spec(stats.weapon)
		var dur := swing_time()
		_melee_step(delta, 1.0 if _t < dur * 0.4 else 0.0)
		if not _move.hit and _t > dur * 0.5:
			_move.hit = true
			_melee_strike(1.3, float(spec.get("damage", 18.0)), "nightstick")
		if _t >= dur:
			_combo_left = 0.0
			_end_melee()
		return
	var hook: bool = _move.combo == 2
	var dur := hook_time if hook else punch_time
	# the hook steps in further, with the weight behind it
	_melee_step(delta, (2.2 if hook else 1.2) if _t < dur * 0.4 else 0.0)
	if not _move.hit and _t > dur * 0.45:
		_move.hit = true
		if hook:
			_melee_strike(1.4, hook_damage, "hook")
		else:
			_melee_strike(1.35, punch_damage, "punch")
	if _t >= dur:
		_combo_left = 0.0 if hook else combo_window
		_end_melee()


func _start_kick() -> void:
	_move = {"hit": false}
	_set_state(State.KICK)
	_travel("fight")


func _kick_move(delta: float) -> void:
	var p := clampf(_t / kick_time, 0.0, 1.0)
	if _kick:
		_kick.phase = p
		_kick.amount = 1.0
	# the body sinks a little on the bent standing knee (the foot stays on the ground)
	model.position.y = -0.07 * KickLeg.windup(p)
	_melee_step(delta, 0.0)
	if not _move.hit and KickLeg.extension(p) > 0.9:
		_move.hit = true
		_melee_strike(0.75, kick_damage, "kick")
	if _t >= kick_time:
		model.position.y = 0.0
		if _kick:
			_kick.amount = 0.0
		_end_melee()


func _dodge(dir: Vector3) -> void:
	_start_roll(dir)
	_move.time = dodge_time
	_move.speed = dodge_speed
	if _anim_tree:
		_anim_tree.set("parameters/roll/speed/scale", 1.45833 / dodge_time * 0.7)


## Keep the feet planted during a strike, with a small step forward.
func _melee_step(delta: float, push: float) -> void:
	var f := _facing()
	var target := f * push
	var hv := Vector2(velocity.x, velocity.z).move_toward(Vector2(target.x, target.z), ground_decel * delta)
	velocity.x = hv.x
	velocity.z = hv.y
	velocity.y = -1.0 if is_on_floor() else velocity.y - _gravity * fall_gravity_scale * delta
	move_and_slide()


func _end_melee() -> void:
	_set_state(State.GROUND if is_on_floor() else State.AIR)
	_travel("fight" if lock_input else "move")
	locked_on = lock_input


## What a punch or kick connects with: a sphere in front of the body at `height`. Loose
## physics objects get a shove; anything with `take_hit(damage, from, kind)` gets hurt.
func _melee_strike(height: float, damage: float, kind: String) -> void:
	var q := PhysicsShapeQueryParameters3D.new()
	var sph := SphereShape3D.new()
	sph.radius = 0.45
	q.shape = sph
	q.transform = Transform3D(Basis(), global_position + Vector3.UP * height + _facing() * melee_reach)
	q.collision_mask = 0xFFFFFFFF
	q.exclude = [get_rid()]
	for hit in get_world_3d().direct_space_state.intersect_shape(q, 8):
		var c: Object = hit.collider
		if c is RigidBody3D:
			(c as RigidBody3D).apply_impulse(_facing() * melee_push + Vector3.UP * melee_push * 0.3)
		if c.has_method("take_hit"):
			c.call("take_hit", damage, self, kind)
		melee_hit.emit(c, damage, kind)


func _setup_kick() -> void:
	var skel: Skeleton3D = model.find_child("Skeleton3D", true, false)
	if skel == null:
		return
	_kick = KickLeg.new()
	_kick.name = "KickLeg"
	skel.add_child(_kick)
	_legs = LegPose.new()
	_legs.name = "LegPose"
	skel.add_child(_legs)
	_strafe = StrafeWarp.new()
	_strafe.name = "StrafeWarp"
	skel.add_child(_strafe)
	skel.move_child(_strafe, 0)          # before the leg and arm modifiers


# ----------------------------------------------------------------- vehicles --
# GTA sequence: F near a vehicle walks to the driver's door, opens it, gets in, shuts it.
# F again: stop, open, get out, shut. Too fast to stop: jump out and tumble (bail), the
# empty vehicle rolls on. Bikes and quads have no doors: a quicker mount and dismount.
# While seated the player is parented to the vehicle's Seat (moves with it, interpolated),
# collision off, and the model's hips are pinned to the seat on top of the Driving clip.

func _try_enter_vehicle() -> bool:
	var best: Vehicle = null
	var best_d := enter_reach
	var best_side := 0
	for n in get_tree().get_nodes_in_group("vehicles"):
		var v := n as Vehicle
		if v == null or v.global_basis.y.y < 0.3 or v.is_wrecked():
			continue
		# someone else at the wheel: only an NPC, and slow enough to catch (GTA carjack)
		if v.driver != null and not (v.is_npc_driven() and v.speed() < jack_speed):
			continue
		var hs: Vector3 = v.get_meta("half_size", Vector3(1, 1, 2.5))
		var near_body := maxf(0.0, global_position.distance_to(v.global_position) - hs.z * 0.6)
		for side in ([0, 1] if v.has_passenger_door() else [0]):
			var d := minf(global_position.distance_to(v.door_spot(side).origin), near_body + side * 0.01)
			if d < best_d:
				best_d = d
				best = v
				best_side = side
	if best == null:
		return false
	# the nearer side when close to the body (not the door spot)
	if best.has_passenger_door():
		var local := best.to_local(global_position)
		best_side = 1 if local.x > 0.0 else 0
	vehicle = best
	locked_on = false
	crouching = false
	_set_body_height(stand_height)
	var jack := best.is_npc_driven()
	if jack:
		best.ai.set("halted", true)
	_move = {"phase": "walk", "t": 0.0, "side": best_side, "jack": jack}
	_set_state(State.ENTER_VEHICLE)
	return true


func _enter_vehicle(delta: float) -> void:
	if vehicle == null or not is_instance_valid(vehicle):
		_abort_vehicle()
		return
	_move.t += delta
	var t: float = _move.t
	match String(_move.phase):
		"walk":
			var spot := vehicle.door_spot(_move.side)
			var to := spot.origin - global_position
			to.y = 0.0
			if to.length() < 0.25 or t > 3.0:
				global_position = Vector3(spot.origin.x, global_position.y, spot.origin.z)
				velocity = Vector3.ZERO
				model.rotation.y = spot.basis.get_euler().y
				if vehicle.has_doors():
					_move.phase = "open"
					_move.t = 0.0
					_travel("interact")
				elif _move.jack:
					_move.phase = "pull"
					_move.t = 0.0
					_travel("jab")
				else:
					_begin_seat_move(true)
				return
			var sp := minf(jog_speed * 0.75, to.length() * 5.0 + 1.0)
			velocity.x = to.normalized().x * sp
			velocity.z = to.normalized().z * sp
			velocity.y = 0.0 if is_on_floor() else velocity.y - _gravity * delta
			_face_towards(to.normalized(), delta)
			_travel("move")
			move_and_slide()
		"open":
			vehicle.set_door(smoothstep(0.18, 0.55, t), _move.side)
			if t >= 0.6:
				if _move.jack and vehicle.is_npc_driven():
					_move.phase = "pull"
					_move.t = 0.0
					_travel("jab")
				else:
					_begin_seat_move(true)
		"pull":
			# a punch, then the driver is dragged out and thrown down (GTA carjack)
			if t >= 0.3 and vehicle.is_npc_driven():
				var out := vehicle.global_basis.x * (1.0 if _move.side == 1 else -1.0)
				var who: Node = vehicle.ai.call("eject", out)
				carjacked.emit(vehicle, who)
			if t >= 0.75:
				_begin_seat_move(true)
		"in":
			var dur: float = _move.dur
			var e := smoothstep(0.0, 1.0, t / dur)
			if _move.has("via"):
				# two legs: door to passenger seat (sitting down), then across
				var via: Vector3 = _move.via
				var e1 := smoothstep(0.0, 1.0, minf(t / (dur * 0.6), 1.0))
				var e2 := smoothstep(0.0, 1.0, maxf(0.0, t - dur * 0.6) / (dur * 0.4))
				_seat_pose(e1, _move.from_pos, _move.from_yaw, 0.0, 0.3)
				position = (_move.from_pos as Vector3).lerp(via, e1).lerp(Vector3.ZERO, e2) + Vector3.UP * sin(e1 * PI) * 0.3
			else:
				_seat_pose(e, _move.from_pos, _move.from_yaw, 0.0, 0.3 if vehicle.has_doors() else 0.45)
				_straddle(smoothstep(0.5, 1.0, e))       # the legs open as the body lands on the seat
			if t >= dur:
				_seat_pose(1.0, Vector3.ZERO, 0.0, 0.0, 0.0)
				if vehicle.has_doors():
					_move.phase = "close"
					_move.t = 0.0
					_travel("drive")
				else:
					_start_driving()
		"close":
			_seat_pose(1.0, Vector3.ZERO, 0.0, 0.0, 0.0)
			vehicle.set_door(1.0 - smoothstep(0.05, 0.4, t), int(_move.get("side", 0)))
			if t >= 0.45:
				_start_driving()


## Reparent into the seat and start moving from where we stand to sitting.
func _begin_seat_move(getting_in: bool) -> void:
	_home = get_parent() if _home == null or getting_in else _home
	_shape_node.disabled = true
	velocity = Vector3.ZERO
	var yaw := model.global_rotation.y
	reparent(vehicle.seat(), true)
	reset_physics_interpolation()
	# the model keeps its world yaw; the root takes the seat's orientation
	rotation = Vector3.ZERO
	model.rotation = Vector3(0, wrapf(yaw - vehicle.seat().global_rotation.y, -PI, PI), 0)
	var side: int = _move.get("side", 0)
	_move = {"phase": "in", "t": 0.0, "from_pos": position, "from_yaw": model.rotation.y,
		"dur": 0.9 if vehicle.has_doors() else 0.6, "side": side}
	if side == 1 and getting_in:
		# in on the passenger seat, then slide across to the wheel
		_move.via = vehicle.passenger_offset()
		_move.dur = 1.5
	_travel("sit_in")
	if _anim_tree:
		_anim_tree.set("parameters/sit_in/speed/scale", 1.29 / (_move.dur as float) * 0.95)


## Seat-local pose: root lerps from `from` to the seat with a little hop (arc), the model
## turns to face forward and the hips are pinned more and more to the seat (e = 0..1).
func _seat_pose(e: float, from: Vector3, from_yaw: float, to_yaw: float, arc: float) -> void:
	position = from.lerp(Vector3.ZERO, e) + Vector3.UP * sin(e * PI) * arc
	rotation = Vector3.ZERO
	model.rotation = Vector3(0, lerp_angle(from_yaw, to_yaw, smoothstep(0.0, 0.7, e)), 0)
	model.position = _hip_align() * e


## Model offset that puts the hips exactly on the player's origin (the seat).
func _hip_align() -> Vector3:
	if _skel == null or _hips < 0:
		return Vector3(0, -0.95, 0)
	var hips_world := _skel.global_transform * _skel.get_bone_global_pose(_hips).origin
	var hips_local := global_transform.affine_inverse() * hips_world
	return model.position - hips_local


func _start_driving() -> void:
	_set_state(State.DRIVE)
	vehicle.set_door(0.0)
	vehicle.set_door(0.0, 1)
	vehicle.set_driver(self)
	_travel("drive")
	if camera_rig:
		camera_rig.set_vehicle(vehicle)
	vehicle_entered.emit(vehicle)


func _drive(_delta: float, use_pressed: bool) -> void:
	if vehicle == null or not is_instance_valid(vehicle):
		_abort_vehicle()
		return
	position = Vector3.ZERO
	rotation = Vector3.ZERO
	model.rotation = Vector3.ZERO
	model.position = _hip_align()
	_straddle(1.0)
	velocity = vehicle.linear_velocity
	head_underwater = vehicle.head_underwater()
	vehicle.throttle = move_input.y
	vehicle.steer_input = move_input.x
	vehicle.handbrake = jump_input
	vehicle.horn = horn_input
	if use_pressed:
		if vehicle.speed() > bail_speed:
			_bail_out()
		else:
			vehicle.throttle = 0.0
			vehicle.handbrake = true
			_move = {"phase": "stop", "t": 0.0}
			_set_state(State.EXIT_VEHICLE)


func _exit_vehicle(delta: float) -> void:
	if vehicle == null or not is_instance_valid(vehicle):
		_abort_vehicle()
		return
	_move.t += delta
	var t: float = _move.t
	match String(_move.phase):
		"stop":
			model.position = _hip_align()
			_straddle(1.0)
			vehicle.throttle = 0.0
			vehicle.steer_input = 0.0
			vehicle.handbrake = true
			head_underwater = vehicle.head_underwater()
			if vehicle.speed() < 1.0 or t > 2.5:
				_move = {"phase": "open" if vehicle.has_doors() else "out", "t": 0.0}
				if not vehicle.has_doors():
					_prepare_out()
		"open":
			model.position = _hip_align()
			vehicle.set_door(smoothstep(0.0, 0.4, t))
			if t >= 0.4:
				_move = {"phase": "out", "t": 0.0}
				_prepare_out()
		"out":
			var dur: float = _move.dur
			var e := smoothstep(0.0, 1.0, t / dur)
			var to: Vector3 = _move.to
			position = Vector3.ZERO.lerp(to, e) + Vector3.UP * sin(e * PI) * 0.25
			rotation = Vector3.ZERO
			model.rotation = Vector3(0, lerp_angle(0.0, _move.to_yaw, smoothstep(0.3, 1.0, e)), 0)
			model.position = _hip_align() * (1.0 - e)
			_straddle(1.0 - smoothstep(0.0, 0.5, e))
			if t >= dur:
				_leave_seat()
				if _in_water(swim_depth):
					_finish_exit()          # sunk: swim out, leave the door open
					_start_water_exit()
				elif vehicle.has_doors():
					_move = {"phase": "close", "t": 0.0}
					_travel("interact")
				else:
					_finish_exit()
		"close":
			vehicle.set_door(1.0 - smoothstep(0.1, 0.5, t))
			velocity.x = 0.0
			velocity.z = 0.0
			velocity.y = 0.0 if is_on_floor() else velocity.y - _gravity * delta
			move_and_slide()
			if t >= 0.55:
				vehicle.set_door(0.0)
				_finish_exit()


## Where to stand after getting out (seat-local): the door spot, or the other side / the
## roof if that is blocked (parked against a wall).
func _prepare_out() -> void:
	var seat := vehicle.seat()
	var spot := vehicle.door_spot().origin + Vector3.UP * 0.05
	var other := vehicle.to_global(vehicle.to_local(spot) * Vector3(-1, 1, 1))
	var choice := spot
	if not _fits(spot, stand_height):
		if _fits(other, stand_height):
			choice = other
		else:
			choice = seat.global_position + vehicle.global_basis.y * 1.6
	var to := seat.to_local(choice)
	_move = {"phase": "out", "t": 0.0, "to": to, "to_yaw": PI * 0.5 if to.x < 0.0 else -PI * 0.5,
		"dur": 0.75 if vehicle.has_doors() else 0.5}
	vehicle.throttle = 0.0
	vehicle.handbrake = true
	vehicle.set_driver(null)
	vehicle.handbrake = true
	if camera_rig:
		camera_rig.set_vehicle(null)
	_travel("sit_out")
	if _anim_tree:
		_anim_tree.set("parameters/sit_out/speed/scale", 1.0 / (_move.dur as float))


## Back to our home parent at the current world spot, standing, collision on.
## On the quad the Driving clip's knees sit too close together (it's a car seat): spread them
## round the wide tank and seat, feet out on the footrests. 0 = the clip as it is.
func _straddle(e: float) -> void:
	if _legs == null:
		return
	var wide := vehicle != null and is_instance_valid(vehicle) and vehicle.model_id == "brutus_monstro"
	_legs.amount = e if wide else 0.0
	_legs.mirror = true
	_legs.together = 0.0
	_legs.thigh = Vector3(-0.7, -0.2, -0.68)     # left leg; mirrored for the right
	_legs.shin = Vector3(-0.32, -0.93, 0.14)


func _leave_seat() -> void:
	if _legs:
		_legs.amount = 0.0
	var yaw := model.global_rotation.y
	var at := global_position
	reparent(_home if _home and is_instance_valid(_home) else get_tree().current_scene, true)
	global_transform = Transform3D(Basis(), at)
	model.rotation = Vector3(0, yaw, 0)
	model.position = Vector3.ZERO
	reset_physics_interpolation()
	_shape_node.disabled = false
	head_underwater = false
	velocity = Vector3.ZERO


func _finish_exit() -> void:
	var v := vehicle
	vehicle = null
	_set_state(State.GROUND if is_on_floor() else State.AIR)
	_travel("move")
	vehicle_exited.emit(v)


## Jump out of a moving vehicle (GTA): thrown clear on the door side, tumble, get hurt.
func _bail_out() -> void:
	var v := vehicle
	var spd := v.speed()
	var vel := v.linear_velocity
	var side := -v.global_basis.x
	var at := v.door_spot().origin + Vector3.UP * 0.4
	v.set_driver(null)
	v.handbrake = false
	v.set_door(1.0)
	if camera_rig:
		camera_rig.set_vehicle(null)
	_leave_seat()
	global_position = at
	reset_physics_interpolation()
	velocity = vel * 0.85 + side * 3.0 + Vector3.UP * 2.5
	var dir := Vector3(velocity.x, 0, velocity.z).normalized()
	model.rotation.y = atan2(-dir.x, -dir.z)
	vehicle = null
	_move = {"dir": dir, "spin": 0.0}
	_set_body_height(crouch_height)
	_set_state(State.BAIL)
	vehicle_exited.emit(v)
	if _ragdoll and spd > 9.0:
		# fast: thrown out limp, tumbling along the ground (GTA)
		_begin_ragdoll(velocity, side * 40.0)
		_set_state(State.BAIL)
	else:
		_travel("roll")
		if _anim_tree:
			var roll_len: float = _anim_tree.get_meta("roll_len", roll_time)
			_anim_tree.set("parameters/roll/speed/scale", roll_len / 0.6)
	# GTA: jumping out hurts a little, a lot only at full speed; armour takes it first
	stats.damage(minf(maxf(0.0, spd - 8.0) * bail_damage_per_ms, bail_damage_max), "bail")


## The vehicle blew up with us in it (VehicleDamage): thrown out limp and badly hurt (GTA:
## almost always WASTED; armour can't stop it all).
func blown_out_of_vehicle(v: Vehicle) -> void:
	if vehicle != v:
		return
	var side := -v.global_basis.x
	_leave_vehicle_now(true)
	global_position = v.global_position + side * 1.6 + Vector3.UP * 1.2
	reset_physics_interpolation()
	var vel := v.linear_velocity + side * 7.0 + Vector3.UP * 7.0
	velocity = vel * 2.0          # dying ragdolls at half the velocity they had (_on_died)
	_set_state(State.AIR)
	stats.damage(260.0, "explosion")
	if not stats.is_dead():
		start_ragdoll(vel)


## Tumbling along the ground after bailing out, until slow enough to get up.
func _bail(delta: float) -> void:
	if _ragdoll and _ragdoll.active:
		_ragdoll_update(delta)
		return
	var on := is_on_floor()
	velocity.y = maxf(velocity.y - _gravity * fall_gravity_scale * delta, -max_fall_speed)
	var h := Vector3(velocity.x, 0, velocity.z)
	if on:
		h = h.move_toward(Vector3.ZERO, 9.0 * delta)
		velocity.x = h.x
		velocity.z = h.z
	move_and_slide()
	# keep rolling (restart the roll clip) while sliding fast
	_move.spin += delta
	if _move.spin > 0.6 and h.length() > 3.0:
		_move.spin = 0.0
		_playback.start("roll")
	if _in_water(swim_depth):
		_set_body_height(stand_height)
		_start_water_exit()
		return
	if on and h.length() < 1.2 and _t > 0.7:
		crouching = not _can_stand()
		_set_body_height(crouch_height if crouching else stand_height)
		_set_state(State.GROUND)
		_travel("crouch" if crouching else "move")


## Out of the vehicle right away (death, teleport, respawn).
func _leave_vehicle_now(keep_position: bool) -> void:
	var v := vehicle
	vehicle = null
	if v and is_instance_valid(v):
		if v.driver == self:
			v.set_driver(null)
		v.set_door(0.0)
	if get_parent() is Marker3D:
		var at := global_position
		if v and is_instance_valid(v):
			at = v.door_spot().origin + Vector3.UP * 0.1
		_leave_seat()
		if keep_position:
			global_position = at
	if camera_rig:
		camera_rig.set_vehicle(null)
	model.position = Vector3.ZERO
	_shape_node.disabled = false


func _abort_vehicle() -> void:
	if _legs:
		_legs.amount = 0.0
	_leave_vehicle_now(true)
	_set_state(State.AIR)
	_travel("move")


func in_vehicle() -> bool:
	return state in [State.DRIVE, State.ENTER_VEHICLE, State.EXIT_VEHICLE] and vehicle != null


# -------------------------------------------------------------------- death --

func _on_died() -> void:
	if vehicle:
		_leave_vehicle_now(true)
	var was_limp := _ragdoll != null and _ragdoll.active
	var vel := velocity
	_set_state(State.DEAD)
	_move = {"fall": 0.0}
	crouching = false
	velocity.x = 0.0
	velocity.z = 0.0
	if _ragdoll and not _in_water(swim_depth):
		# GTA: the body crumples (a limp ragdoll), already limp ones just stay down
		if not was_limp:
			_begin_ragdoll(vel * 0.5, -_facing() * 25.0)
	elif _anim_tree:
		_travel("hit")
	if camera_rig:
		camera_rig.set_death_cam(true)


## Hit reaction, then the body tips over backwards and lies there until main respawns us
## (or, on land, a limp ragdoll that the player body follows).
func _dead(delta: float) -> void:
	if _ragdoll and _ragdoll.active:
		_ragdoll.tick(delta)
		_follow_ragdoll()
		return
	if not _in_water(swim_depth):
		velocity.y = maxf(velocity.y - _gravity * fall_gravity_scale * delta, -max_fall_speed)
	else:
		velocity.y = move_toward(velocity.y, 0.0, 8.0 * delta)
	velocity.x = move_toward(velocity.x, 0.0, 10.0 * delta)
	velocity.z = move_toward(velocity.z, 0.0, 10.0 * delta)
	move_and_slide()
	if _t > 0.35:
		_move.fall = minf(1.0, _move.fall + delta * 2.2)
		var k: float = _move.fall
		model.rotation.x = -PI * 0.5 * k * k
		model.position.y = 0.25 * k


## After WASTED: stand up again at pos with full health.
func respawn(pos: Vector3, yaw := 0.0) -> void:
	stats.revive()
	_end_ragdoll()
	if camera_rig:
		camera_rig.set_death_cam(false)
	oxygen = max_oxygen
	head_underwater = false
	model.rotation.x = 0.0
	model.position = Vector3.ZERO
	_shape_node.disabled = false
	teleport(pos, yaw)
	_travel("move")


# ------------------------------------------------------------------ helpers --

## Teleport (spawn, respawn, later: exiting vehicles).
func teleport(pos: Vector3, yaw := 0.0) -> void:
	if vehicle:
		_leave_vehicle_now(false)
	_end_ragdoll()
	global_position = pos
	velocity = Vector3.ZERO
	_peak_y = -INF
	model.rotation = Vector3(0, yaw, 0)
	crouching = false
	_set_body_height(stand_height)
	_set_state(State.AIR)
	if camera_rig:
		camera_rig.snap_behind(yaw)
	reset_physics_interpolation()


# ------------------------------------------------------------------ ragdoll --

## A vehicle ran into us (Vehicle._hit_people). Walking pace: a shove. Moderate speed: hurt
## and stumble. Fast: hurt more and thrown down limp, over the bonnet.
func hit_by_vehicle(v: Vehicle, vel: Vector3) -> void:
	if state in [State.DEAD, State.DRIVE, State.ENTER_VEHICLE, State.EXIT_VEHICLE, State.RAGDOLL]:
		return
	var away := global_position - v.global_position
	away.y = 0.0
	away = away.normalized()
	var spd := vel.length()
	if spd < Vehicle.HIT_SPEED:
		velocity += (vel * 0.8 + away * 1.5)
		return
	run_over.emit(v, spd)
	stats.damage((spd - Vehicle.HIT_SPEED) * hit_damage_per_ms, "vehicle")
	if stats.health <= 0.0:
		return
	if spd >= hit_knockdown_speed:
		var side := vel.cross(Vector3.UP).normalized() * signf(away.dot(vel.cross(Vector3.UP)) + 0.001)
		start_ragdoll(vel * 0.8 + side * 1.5 + Vector3.UP * minf(spd * 0.3, 5.0), (vel.normalized() + side * 0.4) * spd * 5.0)
	else:
		velocity = vel * 0.9 + away * 2.0 + Vector3.UP * 2.0
		_set_state(State.AIR)
		_travel("hit")


## Go limp: tall falls, fast bail-outs, death; later car hits and punches thrown hard
## enough. `velocity` is the body's speed, `impulse` an extra push (world, N·s).
func start_ragdoll(vel: Vector3, impulse := Vector3.ZERO, point := Vector3.INF) -> void:
	if _ragdoll == null or state in [State.DEAD, State.DRIVE, State.ENTER_VEHICLE, State.EXIT_VEHICLE]:
		return
	_begin_ragdoll(vel, impulse, point)
	_set_state(State.RAGDOLL)


func _begin_ragdoll(vel: Vector3, impulse := Vector3.ZERO, point := Vector3.INF) -> void:
	if _arms:
		_arms.amount = 0.0
	if _kick:
		_kick.amount = 0.0
	model.position = Vector3.ZERO
	_ragdoll.start(vel, impulse, point)
	_move = {"rise": -1.0}
	velocity = Vector3.ZERO
	_shape_node.disabled = true


## Lying there until the body stops, then getting up: the capsule goes to where the hips
## lie, the animation crouches and the ragdoll fades out into it, then stand.
func _ragdoll_update(delta: float) -> void:
	_ragdoll.tick(delta)
	var rise: float = _move.get("rise", -1.0)
	if rise < 0.0:
		_follow_ragdoll()
		if _in_water(swim_depth + 0.3):
			_end_ragdoll()
			_start_water_exit()
			return
		if _ragdoll.settled() and _ragdoll.time() > 1.2 and state != State.DEAD:
			# face so that getting up looks right: towards the feet when on the back
			var hips := _ragdoll.hips()
			var head: Vector3 = _ragdoll.bodies[3].global_position if _ragdoll.bodies.size() > 3 else hips + _facing()
			var d := (hips - head) if _ragdoll.face_up() else (head - hips)
			d.y = 0.0
			if d.length() > 0.05:
				model.global_rotation.y = atan2(-d.x, -d.z)
			_move.rise = 0.0
			crouching = true
			_set_body_height(crouch_height)
			_shape_node.disabled = false
			_travel("crouch")
		return
	rise += delta
	_move.rise = rise
	_ragdoll.sim.influence = 1.0 - smoothstep(0.0, get_up_time * 0.7, rise)
	if rise >= get_up_time:
		_end_ragdoll()
		crouching = not _can_stand()
		_set_body_height(crouch_height if crouching else stand_height)
		_set_state(State.GROUND)
		_travel("crouch" if crouching else "move")


## The (invisible) capsule follows the hips on the ground, so the camera and the HUD follow.
func _follow_ragdoll() -> void:
	var hips := _ragdoll.hips()
	var space := get_world_3d().direct_space_state
	var down := _ray(space, hips + Vector3.UP * 0.5, hips + Vector3.DOWN * 3.0)
	var feet := (down.position as Vector3) if not down.is_empty() else hips + Vector3.DOWN * 0.2
	# keep the skeleton (child of the body) from moving the simulated bones: they live in
	# world space, so moving the body only moves where the pose is read from
	global_position = Vector3(hips.x, feet.y, hips.z)


func _end_ragdoll() -> void:
	if _ragdoll and _ragdoll.active:
		_ragdoll.stop()
	if _shape_node and state != State.DEAD:
		_shape_node.disabled = false


func is_ragdoll() -> bool:
	return _ragdoll != null and _ragdoll.active


## "classic" (the mannequin as it ships) or "colours" (every body part its own colour, grey
## joints). See CharacterSkin.
func set_skin(skin: String) -> void:
	CharacterSkin.apply(model, skin)


func horizontal_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()


func is_crouching() -> bool:
	return crouching or state in [State.ROLL, State.SLIDE]


func _facing() -> Vector3:
	return -model.global_basis.z.slide(Vector3.UP).normalized()


func _face_towards(dir: Vector3, delta: float) -> void:
	var target_yaw := atan2(-dir.x, -dir.z)
	model.rotation.y = lerp_angle(model.rotation.y, target_yaw, 1.0 - exp(-turn_speed * delta))


func _set_state(s: State) -> void:
	if s != State.HANG and model:
		model.position.y = 0.0
		model.rotation.z = 0.0
		model.rotation.x = 0.0
	if s == state:
		return
	state = s
	_t = 0.0
	state_changed.emit(s)


func _set_body_height(h: float) -> void:
	if _shape == null:
		return
	_shape.height = h
	_shape.radius = radius
	_shape_node.position.y = h * 0.5


## True if a standing capsule fits here.
func _can_stand() -> bool:
	return _fits(global_position, stand_height)


func _fits(feet: Vector3, h: float) -> bool:
	var q := PhysicsShapeQueryParameters3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = radius - 0.02
	cap.height = h - 0.1
	q.shape = cap
	q.transform = Transform3D(Basis(), feet + Vector3(0, h * 0.5 + 0.06, 0))
	q.collision_mask = collision_mask
	q.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()


func _ray(space: PhysicsDirectSpaceState3D, a: Vector3, b: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(a, b, collision_mask, [get_rid()])
	return space.intersect_ray(q)


# ------------------------------------------------------------------ animation --

func _setup_animation() -> void:
	var ap: AnimationPlayer = model.find_child("AnimationPlayer", true, false)
	if ap == null:
		push_warning("Player: no AnimationPlayer in model; animations disabled")
		return
	var sm := AnimationNodeStateMachine.new()
	var bs := AnimationNodeBlendSpace1D.new()
	bs.sync = true
	bs.min_space = 0.0
	bs.max_space = 7.5
	# blend points at the speeds the clips were made for; faster than that, the time scale
	# goes up (see _update_animation) so the feet don't slide
	for p in [["Idle", 0.0], ["Walk", 1.8], ["Jog_Fwd", 4.5], ["Sprint", 7.5]]:
		var a := AnimationNodeAnimation.new()
		a.animation = p[0]
		bs.add_blend_point(a, p[1], -1, StringName(p[0]))
	sm.add_node("move", _move_tree(bs, ap), Vector2(300, 100))
	var cb := AnimationNodeBlendSpace1D.new()
	cb.sync = true
	cb.min_space = 0.0
	cb.max_space = crouch_speed
	cb.add_blend_point(_anim_node("Crouch_Idle"), 0.0, -1, &"Crouch_Idle")
	cb.add_blend_point(_anim_node("Crouch_Fwd"), crouch_speed, -1, &"Crouch_Fwd")
	sm.add_node("crouch", cb, Vector2(300, 300))
	var sw := AnimationNodeBlendSpace1D.new()
	sw.min_space = 0.0
	sw.max_space = swim_speed
	sw.add_blend_point(_anim_node("Swim_Idle"), 0.0, -1, &"Swim_Idle")
	sw.add_blend_point(_anim_node("Swim_Fwd"), swim_speed, -1, &"Swim_Fwd")
	sm.add_node("swim", sw, Vector2(100, 300))
	var js := _anim_node("Jump_Start")
	js.use_custom_timeline = true
	js.start_offset = jump_start_offset
	js.timeline_length = ap.get_animation("Jump_Start").length - jump_start_offset
	js.stretch_time_scale = false
	sm.add_node("jump_start", _scaled(js), Vector2(500, 0))
	sm.add_node("air", _anim_node("Jump"), Vector2(700, 100))
	sm.add_node("land", _scaled(_anim_node("Jump_Land")), Vector2(500, 200))
	sm.add_node("roll", _scaled(_anim_node("Roll")), Vector2(700, 300))
	sm.add_node("hang", _anim_node("Jump"), Vector2(900, 100))
	sm.add_node("climb", _scaled(_anim_node("Crouch_Fwd")), Vector2(900, 300))
	sm.add_node("ladder", _scaled(_anim_node("Walk")), Vector2(900, 500))
	sm.add_node("hit", _anim_node("Hit_Chest"), Vector2(1100, 100))
	sm.add_node("fight", _fight_tree(ap), Vector2(1100, 300))
	sm.add_node("jab", _scaled(_anim_node("Punch_Jab")), Vector2(1300, 200))
	sm.add_node("cross", _scaled(_anim_node("Punch_Cross")), Vector2(1300, 400))
	sm.add_node("hook", _scaled(_anim_node("Punch_Cross")), Vector2(1300, 500))
	sm.add_node("swing", _scaled(_anim_node("Sword_Attack")), Vector2(1300, 700))     # nightstick
	sm.add_node("drive", _anim_node("Driving"), Vector2(1500, 100))
	sm.add_node("sit_in", _scaled(_anim_node("Sitting_Enter")), Vector2(1500, 300))
	sm.add_node("sit_out", _scaled(_anim_node("Sitting_Exit")), Vector2(1500, 500))
	sm.add_node("interact", _scaled(_anim_node("Interact")), Vector2(1300, 600))
	sm.add_node("aim", _aim_tree(), Vector2(1100, 500))
	# the slide: the seated pose (legs out in front), leaned back and dropped to the ground in code
	sm.add_node("slide", _anim_node("Sitting_Idle"), Vector2(700, 500))
	sm.add_node("push", _anim_node("Push"), Vector2(1500, 700))

	_connect(sm, "Start", "move", 0.0, AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO)
	for from in ["move", "land", "air", "crouch"]:
		_connect(sm, from, "jump_start", 0.1)
	for from in ["move", "land", "crouch"]:
		_connect(sm, from, "air", 0.18)
	_connect(sm, "jump_start", "air", 0.2, AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO,
		AnimationNodeStateMachineTransition.SWITCH_MODE_AT_END)
	for from in ["air", "jump_start"]:
		_connect(sm, from, "land", 0.1)
		_connect(sm, from, "move", 0.2)
	var land_exit := _connect(sm, "land", "move", 0.22, AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO)
	land_exit.advance_expression = "land_can_exit"
	# the new states connect to everything; longer blends between the calm ones (no snapping),
	# short ones into the quick moves (a punch has to start now)
	var all := ["move", "air", "land", "jump_start", "crouch", "swim", "roll", "hang", "climb", "ladder", "hit", "fight", "jab", "cross",
		"hook", "swing", "drive", "sit_in", "sit_out", "interact", "aim", "slide", "push"]
	var quick := ["jab", "cross", "hook", "swing", "roll", "hit", "jump_start", "slide"]
	var snappy := ["aim", "fight", "move", "crouch"]      # on-foot modes the player flips between
	for a in all:
		for b in all:
			if a != b and not sm.has_transition(a, b):
				var x := 0.22
				if b in quick:
					x = 0.08
				elif a in snappy and b in snappy:
					x = 0.14
				_connect(sm, a, b, x)

	_anim_tree = AnimationTree.new()
	_anim_tree.name = "AnimationTree"
	add_child(_anim_tree)
	_anim_tree.anim_player = _anim_tree.get_path_to(ap)
	_anim_tree.advance_expression_base_node = _anim_tree.get_path_to(self)
	_anim_tree.tree_root = sm
	_anim_tree.set("parameters/jump_start/speed/scale", jump_start_speed)
	_anim_tree.set("parameters/land/speed/scale", land_speed)
	var roll_len := ap.get_animation("Roll").length if ap.has_animation("Roll") else roll_time
	_anim_tree.set("parameters/roll/speed/scale", roll_len / roll_time)
	_anim_tree.set_meta("roll_len", roll_len)
	_anim_tree.set("parameters/climb/speed/scale", 1.6)
	_anim_tree.set("parameters/jab/speed/scale", ap.get_animation("Punch_Jab").length / punch_time * 0.75)
	_anim_tree.set("parameters/cross/speed/scale", ap.get_animation("Punch_Cross").length / punch_time * 0.75)
	_anim_tree.set("parameters/hook/speed/scale", ap.get_animation("Punch_Cross").length / hook_time * 0.8)
	_anim_tree.set("parameters/interact/speed/scale", 2.4)
	if ap.has_animation("Sword_Attack"):
		_anim_tree.set("parameters/swing/speed/scale", ap.get_animation("Sword_Attack").length / swing_time())
	_anim_tree.set("parameters/aim/throw_clip/speed/scale", 1.6)
	_anim_tree.active = true
	_playback = _anim_tree.get("parameters/playback")


## Fighting stance: legs from idle/walk (strafing), upper body in the guard of Punch_Enter
## (which ends with the fists up and holds there).
func _fight_tree(ap: AnimationPlayer) -> AnimationNodeBlendTree:
	var bt := AnimationNodeBlendTree.new()
	var legs := AnimationNodeBlendSpace1D.new()
	legs.min_space = 0.0
	legs.max_space = fight_speed
	legs.add_blend_point(_anim_node("Idle"), 0.0, -1, &"Idle")
	legs.add_blend_point(_anim_node("Walk"), fight_speed, -1, &"Walk")
	bt.add_node("legs", _scaled(legs), Vector2(0, 0))      # time scale -1: walking backwards
	bt.add_node("guard", _anim_node("Punch_Enter"), Vector2(0, 200))
	var blend := _upper_body_blend(ap.get_animation("Punch_Enter"))
	bt.add_node("blend", blend, Vector2(200, 100))
	bt.connect_node("blend", 0, "legs")
	bt.connect_node("blend", 1, "guard")
	bt.connect_node("output", 0, "blend")
	return bt


## A Blend2 that takes only the upper body (spine up, arms, hands) from its second input.
## Walk/jog/sprint, with the reload clip fired over the upper body (reloading on the run).
func _move_tree(bs: AnimationNodeBlendSpace1D, ap: AnimationPlayer) -> AnimationNodeBlendTree:
	var bt := AnimationNodeBlendTree.new()
	bt.add_node("anim", bs, Vector2(0, 0))
	bt.add_node("speed", AnimationNodeTimeScale.new(), Vector2(200, 0))
	bt.connect_node("speed", 0, "anim")
	var rl := AnimationNodeOneShot.new()
	rl.fadein_time = 0.12
	rl.fadeout_time = 0.2
	_upper_body_filter(rl, ap.get_animation("Pistol_Reload"))
	bt.add_node("reload", rl, Vector2(400, 0))
	bt.add_node("reload_clip", _scaled(_anim_node("Pistol_Reload")), Vector2(200, 200))
	bt.connect_node("reload", 0, "speed")
	bt.connect_node("reload", 1, "reload_clip")
	# punching on the move (Vice City): the jab or the cross over the upper body
	var prev := "reload"
	for clip: String in ["Punch_Jab", "Punch_Cross"]:
		var os := AnimationNodeOneShot.new()
		os.fadein_time = 0.05
		os.fadeout_time = 0.15
		_upper_body_filter(os, ap.get_animation(clip))
		var nm := "run_" + clip.to_lower()
		bt.add_node(nm, os, Vector2(600, 0))
		bt.add_node(nm + "_clip", _scaled(_anim_node(clip)), Vector2(400, 200))
		bt.connect_node(nm, 0, prev)
		bt.connect_node(nm, 1, nm + "_clip")
		prev = nm
	bt.connect_node("output", 0, prev)
	return bt


## Limit a node to the upper body's bones (spine up, arms, hands).
static func _upper_body_filter(node: AnimationNode, anim: Animation) -> void:
	node.filter_enabled = true
	for i in anim.get_track_count():
		var path := anim.track_get_path(i)
		var bone := String(path.get_concatenated_subnames())
		for key in ["spine", "neck", "head", "shoulder", "arm", "hand", "f_", "thumb"]:
			if key in bone:
				node.set_filter_path(path, true)
				break


func _upper_body_blend(anim: Animation) -> AnimationNodeBlend2:
	var blend := AnimationNodeBlend2.new()
	blend.filter_enabled = true
	for i in anim.get_track_count():
		var path := anim.track_get_path(i)
		var bone := String(path.get_concatenated_subnames())
		for key in ["spine", "neck", "head", "shoulder", "arm", "hand", "f_", "thumb"]:
			if key in bone:
				blend.set_filter_path(path, true)
				break
	return blend


## Aiming a gun: legs from idle/walk (strafing), the gun arm from the pistol aim poses blended
## by the aim's pitch (down -1, level 0, up 1), with the reload clip fired over it.
func _aim_tree() -> AnimationNodeBlendTree:
	var ap: AnimationPlayer = model.find_child("AnimationPlayer", true, false)
	var bt := AnimationNodeBlendTree.new()
	var legs := AnimationNodeBlendSpace1D.new()
	legs.min_space = 0.0
	legs.max_space = fight_speed
	legs.add_blend_point(_anim_node("Idle"), 0.0, -1, &"Idle")
	legs.add_blend_point(_anim_node("Walk"), fight_speed, -1, &"Walk")
	bt.add_node("legs", _scaled(legs), Vector2(0, 0))      # time scale -1: walking backwards
	var upper := AnimationNodeBlendSpace1D.new()
	upper.min_space = -1.0
	upper.max_space = 1.0
	upper.add_blend_point(_anim_node("Pistol_Aim_Down"), -1.0, -1, &"Down")
	upper.add_blend_point(_anim_node("Pistol_Aim_Neutral"), 0.0, -1, &"Level")
	upper.add_blend_point(_anim_node("Pistol_Aim_Up"), 1.0, -1, &"Up")
	bt.add_node("upper", upper, Vector2(0, 200))
	var rl := AnimationNodeOneShot.new()
	rl.fadein_time = 0.12
	rl.fadeout_time = 0.2
	bt.add_node("reload", rl, Vector2(200, 200))
	bt.add_node("reload_clip", _scaled(_anim_node("Pistol_Reload")), Vector2(0, 400))
	bt.connect_node("reload", 0, "upper")
	bt.connect_node("reload", 1, "reload_clip")
	var th := AnimationNodeOneShot.new()
	th.fadein_time = 0.06
	th.fadeout_time = 0.25
	bt.add_node("throw", th, Vector2(300, 300))
	var throw_clip := _scaled(_anim_node("Punch_Cross"))
	bt.add_node("throw_clip", throw_clip, Vector2(100, 500))
	bt.connect_node("throw", 0, "reload")
	bt.connect_node("throw", 1, "throw_clip")
	bt.add_node("blend", _upper_body_blend(ap.get_animation("Pistol_Aim_Neutral")), Vector2(400, 100))
	bt.connect_node("blend", 0, "legs")
	bt.connect_node("blend", 1, "throw")
	bt.connect_node("output", 0, "blend")
	return bt


func _anim_node(anim_name: String) -> AnimationNodeAnimation:
	var a := AnimationNodeAnimation.new()
	a.animation = anim_name
	return a


func _scaled(node: AnimationNode) -> AnimationNodeBlendTree:
	var bt := AnimationNodeBlendTree.new()
	bt.add_node("anim", node, Vector2(0, 0))
	bt.add_node("speed", AnimationNodeTimeScale.new(), Vector2(200, 0))
	bt.connect_node("speed", 0, "anim")
	bt.connect_node("output", 0, "speed")
	return bt


func _connect(sm: AnimationNodeStateMachine, from: String, to: String, xfade: float,
		advance := AnimationNodeStateMachineTransition.ADVANCE_MODE_ENABLED,
		switch := AnimationNodeStateMachineTransition.SWITCH_MODE_IMMEDIATE) -> AnimationNodeStateMachineTransition:
	var t := AnimationNodeStateMachineTransition.new()
	t.xfade_time = xfade
	t.xfade_curve = _ease_curve()
	t.advance_mode = advance
	t.switch_mode = switch
	sm.add_transition(from, to, t)
	return t


## Ease-in-out for the cross-fades: they start and finish gently instead of a linear blend.
static var _ease: Curve
static func _ease_curve() -> Curve:
	if _ease == null:
		_ease = Curve.new()
		_ease.add_point(Vector2(0, 0), 0.0, 0.0)
		_ease.add_point(Vector2(0.5, 0.5), 1.6, 1.6)
		_ease.add_point(Vector2(1, 1), 0.0, 0.0)
	return _ease


## Strafing in the gun and fighting stances: turn the legs towards the way the player moves
## (StrafeWarp) and play the walk backwards when going back.
func _update_strafe(delta: float, hs: float) -> void:
	if _strafe == null:
		return
	var target := 0.0
	var reverse := false
	var on := (_in_aim or locked_on) and hs > 0.3 and state == State.GROUND
	if on:
		var local := model.global_basis.inverse() * Vector3(velocity.x, 0.0, velocity.z)
		var ang := atan2(-local.x, -local.z)       # 0 ahead, + to the left
		reverse = absf(ang) > STRAFE_BACK
		target = wrapf(ang - PI, -PI, PI) if reverse else ang
		target = clampf(target, -STRAFE_MAX, STRAFE_MAX)
	if reverse != _strafe_reverse:
		_strafe_reverse = reverse
		var sc := -1.0 if reverse else 1.0
		_anim_tree.set("parameters/aim/legs/speed/scale", sc)
		_anim_tree.set("parameters/fight/legs/speed/scale", sc)
	_strafe.yaw = lerp_angle(_strafe.yaw, target, 1.0 - exp(-12.0 * delta))
	_strafe.amount = move_toward(_strafe.amount, 1.0 if on else 0.0, delta * 5.0)


func _travel(s: String) -> void:
	if _playback:
		_playback.travel(s)


func _update_animation(delta: float) -> void:
	if _anim_tree == null:
		return
	var hs := horizontal_speed()
	# map walk/jog/sprint speeds onto the clips' own speeds (1.8 / 4.5 / 7.5 m/s), and play
	# the clip faster by the same ratio so the feet don't slide
	var pos := _gait_blend(hs)
	_anim_tree.set("parameters/move/anim/blend_position", pos)
	_anim_tree.set("parameters/move/speed/scale", clampf(hs / pos, 1.0, 2.1) if pos > 0.6 else 1.0)
	_anim_tree.set("parameters/crouch/blend_position", minf(hs, crouch_speed))
	_anim_tree.set("parameters/swim/blend_position", minf(velocity.length(), swim_speed))
	_anim_tree.set("parameters/fight/blend/blend_amount", 1.0)
	_anim_tree.set("parameters/fight/legs/anim/blend_position", minf(hs, fight_speed))
	_anim_tree.set("parameters/aim/legs/anim/blend_position", minf(hs, fight_speed))
	_update_strafe(delta, hs)
	_anim_tree.set("parameters/aim/blend/blend_amount", 1.0)
	# the reload clip follows the gun's own timer, in whichever state shows it (aiming, or on
	# the move): cut short when the reload is over (or was cancelled), restarted for the time
	# left when that state comes in during one, dropped by the state that isn't showing
	if gun:
		var current_state := _playback.get_current_node() if _playback else &""
		for st: String in ["aim", "move"]:
			var showing := _in_aim if st == "aim" else (not _in_aim and current_state == &"move")
			var path := "parameters/%s/reload/" % st
			var active: bool = _anim_tree.get(path + "active")
			if not showing or not gun.is_armed() or gun.is_throwing():
				if active and not showing:
					_anim_tree.set(path + "request", AnimationNodeOneShot.ONE_SHOT_REQUEST_ABORT)
				continue
			if gun.reloading <= 0.0 and active:
				_anim_tree.set(path + "request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FADE_OUT)
			elif gun.reloading > 0.25 and not active:
				_reload_clip(st, gun.reloading)
	if _in_aim and gun:
		# the arm follows the crosshair up and down (the clips span straight down to straight up)
		var d := gun.aim_point - (global_position + Vector3.UP * 1.45)
		var pitch := atan2(d.y, Vector2(d.x, d.z).length())
		var cur: float = _anim_tree.get("parameters/aim/upper/blend_position")
		_anim_tree.set("parameters/aim/upper/blend_position", lerpf(cur, clampf(pitch / (PI * 0.5), -1.0, 1.0), 1.0 - exp(-18.0 * delta)))
	var current := _playback.get_current_node()
	match state:
		State.GROUND:
			if crouching and current != "crouch":
				_travel("crouch")
			elif not crouching and current == "crouch":
				_travel("move")
		State.AIR:
			if current in ["move", "crouch"] and _air_time > 0.25:
				_travel("air")
		State.LADDER:
			_anim_tree.set("parameters/ladder/speed/scale", absf(_move.get("climb", 0.0)) / ladder_speed * 1.4)
	if current == "land":
		_land_time += delta
		land_can_exit = _land_time > 0.3 or move_input.length() > 0.1
	# arms up for ledges and ladders; hand-over-hand while shimmying
	if _arms:
		_arms.shimmy_dir = _move.get("dir", 0.0) if state == State.HANG else 0.0
		_arms.shimmy_phase = _move.get("phase", 0.0) if state == State.HANG else 0.0
		_arms.legs = state == State.HANG
		var on_bars := state == State.DRIVE and vehicle != null and not vehicle.has_doors()
		var want := 1.0 if state in [State.HANG, State.LADDER] else (0.8 * (1.0 - clampf(_t / float(_move.get("dur", climb_up_time)), 0, 1)) if state == State.CLIMB_UP else 0.0)
		if on_bars:
			want = 1.0
		_arms.amount = move_toward(_arms.amount, want, delta * 6.0)
		_arms.alternate = state == State.LADDER
		if state == State.LADDER:
			_arms.phase += _move.get("climb", 0.0) * delta * 3.0
		_arms.target_world = (Vector3.UP * 1.0 + _facing() * 0.25).normalized()
		# hands on fixed points (two-bone IK): the grips of a quad or a bike, the wall top in a
		# vault, together above the head in a dive
		var grips := []
		if on_bars:
			grips = vehicle.grips()
		elif state == State.VAULT:
			grips = _move.get("grips", [])
			var t := clampf(_t / vault_time, 0.0, 1.0)
			_arms.amount = smoothstep(0.0, 0.18, t) * (1.0 - smoothstep(0.55, 0.85, t))
		elif state == State.CLIMB_UP and _move.has("grips"):
			grips = _move.grips
			var t := clampf(_t / float(_move.get("dur", climb_up_time)), 0.0, 1.0)
			_arms.amount = smoothstep(0.0, 0.12, t) * (1.0 - smoothstep(0.7, 0.95, t))
		elif _dive > 0.02 and state == State.AIR:
			var tip := model.global_transform * Vector3(0, 2.3, -0.1)
			var side := model.global_basis.x * 0.03
			grips = [tip - side, tip + side]
			_arms.amount = _dive
		_arms.use_grips = not grips.is_empty()
		if _arms.use_grips:
			_arms.grips = grips
		# hanging: arms open in a V, hands wider than the shoulders; ladders: hands on the rails
		_arms.spread = 0.26 if state == State.HANG else 0.06


func _gait_blend(hs: float) -> float:
	var speeds := [0.0, walk_speed, jog_speed, sprint_speed]
	var clips := [0.0, 1.8, 4.5, 7.5]
	for i in 3:
		if hs <= speeds[i + 1]:
			return lerpf(clips[i], clips[i + 1], (hs - speeds[i]) / maxf(0.01, speeds[i + 1] - speeds[i]))
	return 7.5


func _setup_arms() -> void:
	var skel: Skeleton3D = model.find_child("Skeleton3D", true, false)
	if skel == null:
		return
	_swim_fx = SwimFx.new()
	_swim_fx.name = "SwimFx"
	_swim_fx.player = self
	add_child(_swim_fx)
	_arms = ArmReach.new()
	_arms.name = "ArmReach"
	skel.add_child(_arms)


func _setup_weapon_holder() -> void:
	var skel: Skeleton3D = model.find_child("Skeleton3D", true, false)
	if skel == null or skel.find_bone("DEF-hand.R") < 0:
		return
	weapon_holder = BoneAttachment3D.new()
	weapon_holder.name = "WeaponHolder"
	weapon_holder.bone_name = "DEF-hand.R"
	skel.add_child(weapon_holder)
