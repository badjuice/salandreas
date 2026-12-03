class_name Player
extends CharacterBody3D
## Third-person on-foot controller, GTA style: move relative to the camera, the character
## turns to face where it's going. Jog by default, hold Shift to sprint, hold Alt to walk,
## Space to jump (with coyote time, input buffering and variable height).
##
## Future hooks: `input_enabled` (vehicles/cutscenes take over), `weapon_holder`
## (a BoneAttachment3D on the right hand), and `move_input`/`sprint_input`/... which tests or
## AI can drive directly when `use_device_input` is false.

signal jumped
signal landed(fall_speed: float)

@export_group("Speeds")
@export var walk_speed := 1.8
@export var jog_speed := 4.5
@export var sprint_speed := 7.5
@export var ground_accel := 28.0
@export var ground_decel := 22.0
@export var air_accel := 5.0
@export var turn_speed := 12.0

@export_group("Jump")
@export var jump_height := 1.1
@export var rise_gravity_scale := 1.8
@export var fall_gravity_scale := 2.6
@export var jump_cut := 0.5             # vertical speed kept when jump is released early
@export var coyote_time := 0.12
@export var jump_buffer_time := 0.15
@export var max_fall_speed := 45.0

@export_group("Animation")
@export var jump_start_offset := 0.35   # skip the long crouch at the start of Jump_Start
@export var jump_start_speed := 1.8
@export var land_speed := 1.6
@export var hard_landing_time := 0.45   # air time after which the landing animation plays

var input_enabled := true
var use_device_input := true
var move_input := Vector2.ZERO      # x = right, y = forward
var sprint_input := false
var walk_input := false
var jump_input := false

var land_can_exit := false          # read by the AnimationTree's advance expression
var weapon_holder: BoneAttachment3D

var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)
var _coyote := 0.0
var _jump_buffer := 0.0
var _jump_held := false
var _rising_from_jump := false
var _air_time := 0.0
var _land_time := 0.0
var _was_on_floor := true
var _anim_tree: AnimationTree
var _playback: AnimationNodeStateMachinePlayback

@onready var model: Node3D = $Model
@onready var camera_rig: CameraRig = $CameraRig


func _ready() -> void:
	floor_snap_length = 0.4
	floor_max_angle = deg_to_rad(50.0)
	floor_constant_speed = true
	_setup_animation()
	_setup_weapon_holder()


func _physics_process(delta: float) -> void:
	if use_device_input:
		_read_device_input()
	if not input_enabled:
		move_input = Vector2.ZERO
		jump_input = false

	var on_floor := is_on_floor()
	# --- horizontal movement, relative to the camera ---------------------------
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
	var target_speed := jog_speed
	if walk_input:
		target_speed = walk_speed
	elif sprint_input:
		target_speed = sprint_speed
	var target := wish * target_speed
	var hv := Vector2(velocity.x, velocity.z)
	var tv := Vector2(target.x, target.z)
	var rate := air_accel
	if on_floor:
		rate = ground_accel if tv.length() >= hv.length() - 0.01 else ground_decel
	hv = hv.move_toward(tv, rate * delta)
	velocity.x = hv.x
	velocity.z = hv.y

	# --- jumping ----------------------------------------------------------------
	_coyote = coyote_time if on_floor else _coyote - delta
	if jump_input and not _jump_held:
		_jump_buffer = jump_buffer_time
	else:
		_jump_buffer -= delta
	if _rising_from_jump and not jump_input and velocity.y > 0.0:
		velocity.y *= jump_cut    # released early: short hop
		_rising_from_jump = false
	_jump_held = jump_input
	if _jump_buffer > 0.0 and _coyote > 0.0:
		velocity.y = sqrt(2.0 * _gravity * rise_gravity_scale * jump_height)
		_jump_buffer = 0.0
		_coyote = 0.0
		on_floor = false
		_rising_from_jump = true
		_travel("jump_start")
		jumped.emit()

	# --- gravity (stronger when falling or when jump is released: variable height) ---
	if not on_floor:
		var scale := rise_gravity_scale if velocity.y > 0.0 and _jump_held else fall_gravity_scale
		velocity.y = maxf(velocity.y - _gravity * scale * delta, -max_fall_speed)
		_air_time += delta

	var fall_speed := -velocity.y
	move_and_slide()
	on_floor = is_on_floor()

	if on_floor and not _was_on_floor:
		_on_landed(fall_speed)
	if on_floor:
		_air_time = 0.0
	if velocity.y <= 0.0:
		_rising_from_jump = false
	_was_on_floor = on_floor

	# --- facing -------------------------------------------------------------------
	var flat := Vector2(velocity.x, velocity.z)
	if flat.length() > 0.3 and wish.length() > 0.1:
		var target_yaw := atan2(-wish.x, -wish.z)
		model.rotation.y = lerp_angle(model.rotation.y, target_yaw, 1.0 - exp(-turn_speed * delta))

	_update_animation(delta, on_floor)
	if camera_rig:
		camera_rig.sprinting = sprint_input and flat.length() > jog_speed + 0.5


func _read_device_input() -> void:
	move_input = Input.get_vector("move_left", "move_right", "move_back", "move_forward")
	sprint_input = Input.is_action_pressed("sprint")
	walk_input = Input.is_action_pressed("walk")
	jump_input = Input.is_action_pressed("jump")


func _on_landed(fall_speed: float) -> void:
	landed.emit(fall_speed)
	if _air_time > hard_landing_time:
		_land_time = 0.0
		land_can_exit = false
		_travel("land")
	else:
		_travel("move")


## Teleport (spawn, respawn, later: exiting vehicles).
func teleport(pos: Vector3, yaw := 0.0) -> void:
	global_position = pos
	velocity = Vector3.ZERO
	model.rotation.y = yaw
	if camera_rig:
		camera_rig.snap_behind(yaw)
	reset_physics_interpolation()


func horizontal_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()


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
	bs.max_space = sprint_speed
	for p in [["Idle", 0.0], ["Walk", walk_speed], ["Jog_Fwd", jog_speed], ["Sprint", sprint_speed]]:
		var a := AnimationNodeAnimation.new()
		a.animation = p[0]
		bs.add_blend_point(a, p[1], -1, StringName(p[0]))
	sm.add_node("move", bs, Vector2(300, 100))
	var js := _anim_node("Jump_Start")
	js.use_custom_timeline = true
	js.start_offset = jump_start_offset
	js.timeline_length = ap.get_animation("Jump_Start").length - jump_start_offset
	js.stretch_time_scale = false
	sm.add_node("jump_start", _scaled(js), Vector2(500, 0))
	sm.add_node("air", _anim_node("Jump"), Vector2(700, 100))
	sm.add_node("land", _scaled(_anim_node("Jump_Land")), Vector2(500, 200))

	_connect(sm, "Start", "move", 0.0, AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO)
	for from in ["move", "land", "air"]:
		_connect(sm, from, "jump_start", 0.1)
	for from in ["move", "land"]:
		_connect(sm, from, "air", 0.25)
	_connect(sm, "jump_start", "air", 0.2, AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO,
		AnimationNodeStateMachineTransition.SWITCH_MODE_AT_END)
	for from in ["air", "jump_start"]:
		_connect(sm, from, "land", 0.08)
		_connect(sm, from, "move", 0.2)
	var land_exit := _connect(sm, "land", "move", 0.3, AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO)
	land_exit.advance_expression = "land_can_exit"

	_anim_tree = AnimationTree.new()
	_anim_tree.name = "AnimationTree"
	add_child(_anim_tree)
	_anim_tree.anim_player = _anim_tree.get_path_to(ap)
	_anim_tree.advance_expression_base_node = _anim_tree.get_path_to(self)
	_anim_tree.tree_root = sm
	_anim_tree.set("parameters/jump_start/speed/scale", jump_start_speed)
	_anim_tree.set("parameters/land/speed/scale", land_speed)
	_anim_tree.active = true
	_playback = _anim_tree.get("parameters/playback")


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
	t.advance_mode = advance
	t.switch_mode = switch
	sm.add_transition(from, to, t)
	return t


func _travel(state: String) -> void:
	if _playback:
		_playback.travel(state)


func _update_animation(delta: float, on_floor: bool) -> void:
	if _anim_tree == null:
		return
	_anim_tree.set("parameters/move/blend_position", horizontal_speed())
	var current := _playback.get_current_node()
	if not on_floor and current == "move" and _air_time > 0.25:
		_travel("air")
	if current == "land":
		_land_time += delta
		land_can_exit = _land_time > 0.45 or move_input.length() > 0.1


func _setup_weapon_holder() -> void:
	var skel: Skeleton3D = model.find_child("Skeleton3D", true, false)
	if skel == null or skel.find_bone("DEF-hand.R") < 0:
		return
	weapon_holder = BoneAttachment3D.new()
	weapon_holder.name = "WeaponHolder"
	weapon_holder.bone_name = "DEF-hand.R"
	skel.add_child(weapon_holder)
