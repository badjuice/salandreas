class_name KickLeg
extends SkeletonModifier3D
## Front kick with the right leg on top of the fighting stance (the animation library has no
## kick clip). `phase` runs 0..1 through the kick:
##   wind-up (0..0.4): weight back, the standing knee bends, the kicking knee comes up and the
##     shin folds tight under it (chamber), torso leaning back a little
##   snap (0.42..0.55): the shin shoots out, hold, then pull back and put the foot down
## `amount` blends it in. Works in global bone space like ArmReach.

var phase := 0.0
var amount := 0.0

var _thigh := -1
var _shin := -1
var _foot := -1
var _spine := -1
var _thigh_l := -1
var _shin_l := -1
var _foot_l := -1


func _ready() -> void:
	var sk := get_skeleton()
	if sk:
		_thigh = sk.find_bone("DEF-thigh.R")
		_shin = sk.find_bone("DEF-shin.R")
		_foot = sk.find_bone("DEF-foot.R")
		_spine = sk.find_bone("DEF-spine.001")
		_thigh_l = sk.find_bone("DEF-thigh.L")
		_shin_l = sk.find_bone("DEF-shin.L")
		_foot_l = sk.find_bone("DEF-foot.L")


## 0..1: how far out the foot is (the hit lands near 1).
static func extension(p: float) -> float:
	return smoothstep(0.42, 0.55, p) * (1.0 - smoothstep(0.7, 0.9, p))


## 0..1: how far into the wind-up (weight back, knees bent).
static func windup(p: float) -> float:
	return smoothstep(0.0, 0.3, p) * (1.0 - smoothstep(0.82, 1.0, p))


func _process_modification() -> void:
	if amount <= 0.001 or _thigh < 0 or _shin < 0 or _foot < 0:
		return
	var sk := get_skeleton()
	var to_skel := sk.global_basis.orthonormalized().inverse()
	var fwd := (to_skel * _forward()).normalized()
	var up := (to_skel * Vector3.UP).normalized()
	var p := phase
	var wind := windup(p)
	var knee := smoothstep(0.05, 0.38, p) * (1.0 - smoothstep(0.78, 1.0, p))   # thigh raised
	var snap := extension(p)                                                  # shin out
	# the standing leg: knee bent through the whole kick (weight sits down on it)
	if _thigh_l >= 0 and _shin_l >= 0 and _foot_l >= 0:
		_aim(sk, _thigh_l, _shin_l, (-up + fwd * 0.32 * wind).normalized().lerp(-up, 1.0 - amount).normalized())
		_aim(sk, _shin_l, _foot_l, (-up - fwd * 0.3 * wind).normalized().lerp(-up, 1.0 - amount).normalized())
	# kicking leg: thigh up, shin folded back under it (chamber), then snapped out
	var thigh_dir := (-up).lerp((fwd * 0.85 + up * 0.38).normalized(), knee).normalized()
	var fold := (-up * 0.55 - fwd * 0.85).normalized()                         # heel to the backside
	var shin_rest := (-up + fwd * 0.2).normalized().lerp(fold, knee * (1.0 - snap)).normalized()
	var shin_dir := shin_rest.lerp((fwd + up * 0.3).normalized(), snap).normalized()
	_aim(sk, _thigh, _shin, thigh_dir.lerp(-up, 1.0 - amount).normalized())
	_aim(sk, _shin, _foot, shin_dir.lerp(-up, 1.0 - amount).normalized())
	# lean back: a little in the wind-up, more as the leg goes out (balance)
	var lean := 0.1 * wind + 0.14 * snap
	if _spine >= 0 and lean > 0.0:
		var gp := sk.get_bone_global_pose(_spine)
		var side := fwd.cross(up).normalized()
		var q := Quaternion(side, -lean * amount)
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
