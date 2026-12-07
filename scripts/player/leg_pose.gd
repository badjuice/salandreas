class_name LegPose
extends SkeletonModifier3D
## Poses both legs from directions in the model's frame (x right, y up, -z forward), on top of
## whatever the animation does, blended by `amount`. The animation library has no vault or
## dive clips, so these are built from the clips we have plus this:
##   vault: both knees tucked up and swung to one side as the body goes over the wall
##   dive:  legs straight and together, toes pointed
## `mirror` mirrors x for the right leg (knees apart, symmetric); without it both legs take
## the same direction (together, to one side).

var amount := 0.0
var thigh := Vector3(0, -1, 0)
var shin := Vector3(0, -1, 0)
var mirror := false
var together := 0.0           # pulls the knees towards the middle (0..1)

var _bones: Array = []        # [thigh, shin, foot, side(-1 left, +1 right)]


func _ready() -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	for side: String in ["L", "R"]:
		var t := sk.find_bone("DEF-thigh." + side)
		var s := sk.find_bone("DEF-shin." + side)
		var f := sk.find_bone("DEF-foot." + side)
		if t >= 0 and s >= 0 and f >= 0:
			_bones.append([t, s, f, -1.0 if side == "L" else 1.0])


func _process_modification() -> void:
	if amount <= 0.001 or _bones.is_empty():
		return
	var sk := get_skeleton()
	var to_skel := sk.global_basis.orthonormalized().inverse()
	var m := _model_basis()
	for b: Array in _bones:
		var s: float = b[3]
		var th := thigh
		var sh := shin
		if mirror and s > 0.0:
			th.x = -th.x
			sh.x = -sh.x
		var hip := sk.get_bone_global_pose(b[0]).origin
		# knees together: aim slightly towards the middle line
		var mid_pull := Vector3(-s * 0.12 * together, 0, 0)
		var td := (to_skel * (m * (th + mid_pull))).normalized()
		var sd := (to_skel * (m * sh)).normalized()
		var cur_t := (sk.get_bone_global_pose(b[1]).origin - hip).normalized()
		var cur_s := (sk.get_bone_global_pose(b[2]).origin - sk.get_bone_global_pose(b[1]).origin).normalized()
		_aim(sk, b[0], b[1], cur_t.slerp(td, amount).normalized())
		_aim(sk, b[1], b[2], cur_s.slerp(sd, amount).normalized())


func _model_basis() -> Basis:
	var n: Node = self
	while n and n.name != "Model":
		n = n.get_parent()
	return (n as Node3D).global_basis.orthonormalized() if n is Node3D else Basis()


func _aim(sk: Skeleton3D, bone: int, child: int, dir: Vector3) -> void:
	var gp := sk.get_bone_global_pose(bone)
	var cur := sk.get_bone_global_pose(child).origin - gp.origin
	if cur.length() < 1e-5 or dir.length() < 1e-5:
		return
	cur = cur.normalized()
	if cur.dot(dir) > 0.9999:
		return
	var axis := cur.cross(dir)
	var q := Quaternion(cur, dir) if axis.length() > 1e-5 else Quaternion()
	var new_basis := Basis(q) * gp.basis
	var parent := sk.get_bone_parent(bone)
	var pb := sk.get_bone_global_pose(parent).basis if parent >= 0 else Basis()
	sk.set_bone_pose_rotation(bone, (pb.inverse() * new_basis).get_rotation_quaternion())
