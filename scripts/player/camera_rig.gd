class_name CameraRig
extends Node3D
## Third-person orbit camera. Mouse controls yaw/pitch, a SpringArm3D keeps the camera out
## of walls, and the field of view widens a little while sprinting. Runs as top_level and
## follows the target's interpolated position, so it stays smooth at any frame rate.

const MINIMAP_LAYER := 1 << 19

@export var target_path: NodePath = ^".."
@export var height := 1.55
@export var distance := 3.8
@export var mouse_sensitivity := 0.0025
@export var min_pitch_deg := -70.0
@export var max_pitch_deg := 35.0
@export var default_pitch_deg := -12.0
@export var follow_sharpness := 25.0
@export var base_fov := 70.0
@export var sprint_fov := 78.0

var sprinting := false
## Aiming a gun (GTA SA): the camera swings over the right shoulder, closer, narrower.
var aiming := false
@export var aim_distance := 1.75
@export var aim_shoulder := 0.62
@export var aim_fov := 50.0
var _aim := 0.0
var _shake := 0.0
var _shake_t := 0.0
var _applied_punch := 0.0
var _punch := 0.0             # FOV kick (degrees), an explosion's blast or a heavy shot
## Which shoulder the aim camera sits over: 1 right, -1 left (Shift while aiming swaps it).
var shoulder := 1.0
var _side := 1.0
## Sniper zoom while aiming (no scope, just a narrower view): the aim FOV, 0 = not zoomed.
var zoom_fov := 0.0
const ZOOM_MIN_FOV := 7.0
## Chase camera while driving (GTA): further back and higher per model, swings back behind the
## direction of travel when the mouse is left alone, wider field of view with speed.
var vehicle: Vehicle
var _foot := {}
var _idle := 0.0
## WASTED camera (GTA SA): rises above the body and sways side to side, looking down.
var death_cam := false
var _death_t := 0.0
var _death_yaw := 0.0

@onready var yaw_node: Node3D = $Yaw
@onready var pitch_node: Node3D = $Yaw/Pitch
@onready var arm: SpringArm3D = $Yaw/Pitch/SpringArm3D
@onready var camera: Camera3D = $Yaw/Pitch/SpringArm3D/Camera3D
@onready var target: Node3D = get_node(target_path)


func _ready() -> void:
	top_level = true
	arm.spring_length = distance
	pitch_node.rotation.x = deg_to_rad(default_pitch_deg)
	camera.fov = base_fov
	camera.cull_mask &= ~MINIMAP_LAYER
	if target is CollisionObject3D:
		arm.add_excluded_object(target.get_rid())
	# a sphere instead of a thin ray (never slips under the ground at grazing angles), and it
	# stops at vehicles and props too, not only the world: never under or inside a car
	var sp := SphereShape3D.new()
	sp.radius = 0.3
	arm.shape = sp
	arm.margin = 0.1
	arm.collision_mask = 1 | 4 | 8
	global_position = target.global_position + Vector3.UP * height
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and not death_cam:
		# slower turning when the view is zoomed in, so the crosshair moves the same on screen
		rotate_by(event.relative * mouse_sensitivity * clampf(camera.fov / base_fov, 0.1, 1.0))
		_idle = 0.0
	elif event.is_action_pressed("toggle_mouse"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED \
			else Input.MOUSE_MODE_CAPTURED
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not DevMenu.open and not BigMap.open:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func rotate_by(delta: Vector2) -> void:
	yaw_node.rotation.y = wrapf(yaw_node.rotation.y - delta.x, -PI, PI)
	pitch_node.rotation.x = clampf(pitch_node.rotation.x - delta.y,
		deg_to_rad(min_pitch_deg), deg_to_rad(max_pitch_deg))


func _process(delta: float) -> void:
	var goal := target.get_global_transform_interpolated().origin + Vector3.UP * height
	global_position = global_position.lerp(goal, 1.0 - exp(-follow_sharpness * delta))
	if death_cam:
		_death_t += delta / maxf(0.05, Engine.time_scale)     # real time: WASTED slows the game
		var k := 1.0 - exp(-0.9 * _death_t)
		var rd := delta / maxf(0.05, Engine.time_scale)
		arm.spring_length = lerpf(arm.spring_length, distance + 7.0 * k, 1.0 - exp(-2.0 * rd))
		pitch_node.rotation.x = lerp_angle(pitch_node.rotation.x, deg_to_rad(-62.0), 1.0 - exp(-1.5 * rd))
		yaw_node.rotation.y = _death_yaw + sin(_death_t * 1.1) * 0.45 * k
	_aim = move_toward(_aim, 1.0 if aiming and vehicle == null and not death_cam else 0.0, delta * 6.0)
	var ae := smoothstep(0.0, 1.0, _aim)
	_side = move_toward(_side, shoulder, delta * 6.0)
	pitch_node.position.x = aim_shoulder * ae * (smoothstep(-1.0, 1.0, _side) * 2.0 - 1.0)
	if not aiming:
		zoom_fov = 0.0
	if not death_cam:
		var want_len := lerpf(distance, aim_distance, ae)
		arm.spring_length = lerpf(arm.spring_length, want_len, 1.0 - exp(-(4.0 + 14.0 * _aim) * delta))
	var fov_goal := sprint_fov if sprinting else base_fov
	fov_goal = lerpf(fov_goal, zoom_fov if zoom_fov > 0.0 else aim_fov, ae)
	if vehicle and is_instance_valid(vehicle):
		_idle += delta
		var vel := vehicle.linear_velocity
		var spd := Vector2(vel.x, vel.z).length()
		if _idle > 1.0 and spd > 2.0:
			var dir := vel if vehicle.forward_speed() > -0.5 else -vehicle.global_basis.z
			var want := atan2(-dir.x, -dir.z)
			var k := 1.0 - exp(-clampf(spd / 10.0, 0.3, 1.0) * 2.2 * delta)
			yaw_node.rotation.y = lerp_angle(yaw_node.rotation.y, want, k)
			pitch_node.rotation.x = lerp_angle(pitch_node.rotation.x, deg_to_rad(-12.0), k)
		fov_goal = base_fov + clampf(spd / 35.0, 0.0, 1.0) * 14.0
	# the punch rides on top of the eased field of view (taken off before easing, put back after)
	var fov_base := lerpf(camera.fov - _applied_punch, fov_goal, 1.0 - exp(-(10.0 if zoom_fov > 0.0 else 4.0) * delta))
	_punch = move_toward(_punch, 0.0, delta * maxf(12.0, absf(_punch) * 6.0))
	_applied_punch = _punch
	camera.fov = fov_base + _punch
	# shake: a few sines at odd rates (smooth, not frame-to-frame noise), a little roll
	_shake = maxf(0.0, _shake - delta * 1.1)
	_shake_t += delta * (18.0 + 10.0 * _shake)
	var sk := _shake * _shake * 0.3
	camera.h_offset = (sin(_shake_t * 1.0) * 0.6 + sin(_shake_t * 2.3 + 1.7) * 0.4) * sk
	camera.v_offset = (sin(_shake_t * 1.3 + 0.5) * 0.6 + sin(_shake_t * 2.9 + 2.2) * 0.4) * sk
	camera.rotation.z = sin(_shake_t * 0.9 + 0.3) * sk * 0.05


## Shift while aiming: over the other shoulder.
func swap_shoulder() -> void:
	shoulder = -shoulder


## Mouse wheel while aiming the sniper rifle: +1 zooms in, -1 out (back to the plain aim view).
func zoom_step(dir: int) -> void:
	var f := zoom_fov if zoom_fov > 0.0 else aim_fov
	f = f * pow(0.7, dir)
	zoom_fov = 0.0 if f >= aim_fov - 0.5 else clampf(f, ZOOM_MIN_FOV, aim_fov)


## An explosion nearby: the camera shakes (0..1), dying away over a second.
func shake(amount: float) -> void:
	_shake = maxf(_shake, amount)


## A kick of the field of view (degrees; positive widens): a blast's push, a heavy gun's shot.
func punch(degrees: float) -> void:
	_punch = degrees if absf(degrees) > absf(_punch) else _punch


func yaw() -> float:
	return yaw_node.rotation.y


## Basis with only the camera's yaw (used for camera-relative movement and the minimap).
func yaw_basis() -> Basis:
	return Basis(Vector3.UP, yaw_node.rotation.y)


func snap_behind(target_yaw: float) -> void:
	yaw_node.rotation.y = target_yaw
	pitch_node.rotation.x = deg_to_rad(default_pitch_deg)
	global_position = target.global_position + Vector3.UP * height


func set_vehicle(v: Vehicle) -> void:
	if _foot.is_empty():
		_foot = {"distance": distance, "height": height}
	if vehicle and is_instance_valid(vehicle):
		arm.remove_excluded_object(vehicle.get_rid())
	vehicle = v
	_idle = 2.0
	if v:
		arm.add_excluded_object(v.get_rid())    # not the car we sit in
		var cam: Array = v.spec.get("cam", [6.0, 2.0])
		distance = cam[0]
		height = float(cam[1]) - v.to_local(v.seat().global_position).y
	else:
		distance = _foot.distance
		height = _foot.height


func set_death_cam(on: bool) -> void:
	death_cam = on
	_death_t = 0.0
	_death_yaw = yaw_node.rotation.y
	if not on:
		arm.spring_length = distance
