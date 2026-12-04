class_name ArmReach
extends SkeletonModifier3D
## Raises both arms towards a world direction on top of whatever animation plays: used for
## hanging from ledges, climbing up and ladders (the animation library has no climbing
## clips). `amount` blends it in, `alternate` swings the arms in turn (ladder hand-over-hand)
## driven by `phase`.
## Works in global bone space, so it doesn't depend on the rig's bone axes.

@export var amount := 0.0
var target_world := Vector3.UP
var alternate := false
var phase := 0.0
var spread := 0.06        # outward tilt of each arm: ~0 keeps the hands at shoulder width

const ARMS := [["DEF-upper_arm.L", "DEF-forearm.L", "DEF-hand.L", -1.0],
	["DEF-upper_arm.R", "DEF-forearm.R", "DEF-hand.R", 1.0]]

var _ids := []


func _ready() -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	for a in ARMS:
		var ids := [sk.find_bone(a[0]), sk.find_bone(a[1]), sk.find_bone(a[2]), a[3]]
		if ids[0] >= 0 and ids[1] >= 0 and ids[2] >= 0:
			_ids.append(ids)


func _process_modification() -> void:
	if amount <= 0.001 or _ids.is_empty():
		return
	var sk := get_skeleton()
	var to_skel := sk.global_basis.orthonormalized().inverse()
	var up := (to_skel * target_world).normalized()
	# the character's right in skeleton space (perpendicular to up and forward); .L arms
	# (s = -1) tilt to the left, .R arms to the right, so the hands stay apart
	var fwd := (to_skel * get_parent_node_3d_forward()).normalized()
	var side := fwd.cross(up).normalized()
	for ids in _ids:
		var s: float = ids[3]
		var dir := up + side * s * spread
		if alternate:
			dir += up * sin(phase + (0.0 if s < 0.0 else PI)) * 0.35 + fwd * 0.15
		dir = dir.normalized()
		_aim(sk, ids[0], ids[1], dir)
		_aim(sk, ids[1], ids[2], dir)


## Rotate `bone` (in global pose space) so the direction to `child` turns towards `dir`.
func _aim(sk: Skeleton3D, bone: int, child: int, dir: Vector3) -> void:
	var gp := sk.get_bone_global_pose(bone)
	var cp := sk.get_bone_global_pose(child)
	var cur := cp.origin - gp.origin
	if cur.length() < 1e-5:
		return
	cur = cur.normalized()
	if cur.dot(dir) > 0.9999:
		return
	var q := Quaternion(cur, dir)
	q = Quaternion.IDENTITY.slerp(q, clampf(amount, 0.0, 1.0))
	var new_basis := Basis(q) * gp.basis
	var parent := sk.get_bone_parent(bone)
	var parent_basis := sk.get_bone_global_pose(parent).basis if parent >= 0 else Basis()
	sk.set_bone_pose_rotation(bone, (parent_basis.inverse() * new_basis).get_rotation_quaternion())


func get_parent_node_3d_forward() -> Vector3:
	# the player's Model node faces -Z; the modifier sits under it (Model/Mannequin/.../Skeleton3D)
	var n: Node = self
	while n and n.name != "Model":
		n = n.get_parent()
	if n is Node3D:
		return -(n as Node3D).global_basis.z
	return Vector3.FORWARD
