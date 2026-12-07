class_name KickLeg
extends SkeletonModifier3D
## Front kick with the right leg on top of the fighting stance (the animation library has no
## kick clip). `phase` runs 0..1 through the kick: chamber (knee up, shin hanging), snap the
## shin out, hold, pull back. `amount` blends it in. Works in global bone space like ArmReach.

var phase := 0.0
var amount := 0.0

var _thigh := -1
var _shin := -1
var _foot := -1
var _spine := -1


func _ready() -> void:
	var sk := get_skeleton()
	if sk:
		_thigh = sk.find_bone("DEF-thigh.R")
		_shin = sk.find_bone("DEF-shin.R")
		_foot = sk.find_bone("DEF-foot.R")
		_spine = sk.find_bone("DEF-spine.001")


## 0..1: how far out the foot is (the hit lands near 1).
static func extension(p: float) -> float:
	return smoothstep(0.25, 0.45, p) * (1.0 - smoothstep(0.65, 0.9, p))


func _process_modification() -> void:
	if amount <= 0.001 or _thigh < 0 or _shin < 0 or _foot < 0:
		return
	var sk := get_skeleton()
	var to_skel := sk.global_basis.orthonormalized().inverse()
	var fwd := (to_skel * _forward()).normalized()
	var up := (to_skel * Vector3.UP).normalized()
	var p := phase
	var knee := smoothstep(0.0, 0.25, p) * (1.0 - smoothstep(0.8, 1.0, p))   # thigh raised
	var snap := extension(p)                                               # shin out
	var thigh_dir := (-up).lerp((fwd * 0.85 + up * 0.35).normalized(), knee).normalized()
	var shin_dir := (-up + fwd * 0.25).normalized().lerp((fwd + up * 0.3).normalized(), snap).normalized()
	_aim(sk, _thigh, _shin, thigh_dir.lerp(-up, 1.0 - amount).normalized())
	_aim(sk, _shin, _foot, shin_dir.lerp(-up, 1.0 - amount).normalized())
	# lean back a little for balance as the leg goes out
	if _spine >= 0 and snap > 0.0:
		var gp := sk.get_bone_global_pose(_spine)
		var side := fwd.cross(up).normalized()
		var q := Quaternion(side, -0.18 * snap * amount)
		var parent := sk.get_bone_parent(_spine)
		var pb := sk.get_bone_global_pose(parent).basis if parent >= 0 else Basis()
		sk.set_bone_pose_rotation(_spine, (pb.inverse() * (Basis(q) * gp.basis)).get_rotation_quaternion())


func _aim(sk: Skeleton3D, bone: int, child: int, dir: Vector3) -> void:
	var gp := sk.get_bone_global_pose(bone)
	var cur := sk.get_bone_global_pose(child).origin - gp.origin
	if cur.length() < 1e-5:
		return
	cur = cur.normalized()
	if cur.dot(dir) > 0.9999:
		return
	var new_basis := Basis(Quaternion(cur, dir)) * gp.basis
	var parent := sk.get_bone_parent(bone)
	var pb := sk.get_bone_global_pose(parent).basis if parent >= 0 else Basis()
	sk.set_bone_pose_rotation(bone, (pb.inverse() * new_basis).get_rotation_quaternion())


func _forward() -> Vector3:
	var n: Node = self
	while n and n.name != "Model":
		n = n.get_parent()
	return -(n as Node3D).global_basis.z if n is Node3D else Vector3.FORWARD
