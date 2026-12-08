class_name StrafeWarp
extends SkeletonModifier3D
## Strafing without strafe clips: the animation library only has a forward walk, so while the
## body faces the aim (gun stance, fighting stance) the hips and legs are turned towards the
## way the player actually moves, and the spine turns back by the same angle so the chest,
## arms and head stay on target. Walking backwards plays the walk in reverse (the player sets
## the clip's time scale) and the hips turn by the remainder.
## `yaw` is the lower body's turn about the up axis (radians, + to the left), `amount` 0..1.
## Runs first among the skeleton's modifiers so the arm IK works on the final chest.

var amount := 0.0
var yaw := 0.0

var _hips := -1
var _spine := -1


func _ready() -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	_hips = sk.find_bone("DEF-hips")
	_spine = sk.find_bone("DEF-spine.001")


func _process_modification() -> void:
	if amount <= 0.001 or absf(yaw) < 0.001 or _hips < 0 or _spine < 0:
		return
	var sk := get_skeleton()
	var turn := Basis(Vector3.UP, yaw * amount)
	var hips_g := sk.get_bone_global_pose(_hips)
	var spine_g := sk.get_bone_global_pose(_spine)
	var parent := sk.get_bone_parent(_hips)
	var pb := sk.get_bone_global_pose(parent).basis if parent >= 0 else Basis()
	# hips (and with them the legs) turned about their own position
	var new_hips := turn * hips_g.basis
	sk.set_bone_pose_rotation(_hips, (pb.inverse() * new_hips).get_rotation_quaternion())
	# the spine keeps the orientation it had: its local rotation against the turned hips
	sk.set_bone_pose_rotation(_spine, (new_hips.inverse() * spine_g.basis).get_rotation_quaternion())
