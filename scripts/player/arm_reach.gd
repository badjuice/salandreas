class_name ArmReach
extends SkeletonModifier3D
## Raises both arms towards a world direction on top of whatever animation plays: used for
## hanging from ledges, climbing up and ladders (the animation library has no climbing
## clips). `amount` blends it in, `alternate` swings the arms in turn (ladder hand-over-hand)
## driven by `phase`. While hanging, `shimmy_dir`/`shimmy_phase` (from the Player) animate a
## hand-over-hand shimmy: the lead hand lifts off and reaches out, the body follows, then the
## trailing hand catches up; `legs` lets the legs dangle and sway with it.
## Works in global bone space, so it doesn't depend on the rig's bone axes.

@export var amount := 0.0
var target_world := Vector3.UP
var alternate := false
var phase := 0.0
var spread := 0.06        # outward tilt of each arm: ~0 keeps the hands at shoulder width
var shimmy_dir := 0.0     # -1 left, 1 right, 0 still
var shimmy_phase := 0.0   # 0..1 through one step
var legs := false
## Hands on two world points instead (handlebar grips of a quad or a bike): two-bone IK per
## arm, elbows bent out and down. grips = [left, right] in world space.
var use_grips := false
var grips: Array = []

const REACH := 0.6        # extra outward tilt of a reaching hand
const LEGS := [["DEF-thigh.L", "DEF-shin.L", "DEF-foot.L", -1.0],
	["DEF-thigh.R", "DEF-shin.R", "DEF-foot.R", 1.0]]
var _leg_ids := []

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
	for a in LEGS:
		var ids := [sk.find_bone(a[0]), sk.find_bone(a[1]), sk.find_bone(a[2]), a[3]]
		if ids[0] >= 0 and ids[1] >= 0 and ids[2] >= 0:
			_leg_ids.append(ids)


func _process_modification() -> void:
	if amount <= 0.001 or _ids.is_empty():
		return
	var sk := get_skeleton()
	if use_grips and grips.size() == 2:
		_grip(sk)
		return
	var to_skel := sk.global_basis.orthonormalized().inverse()
	var up := (to_skel * target_world).normalized()
	# the character's right in skeleton space (perpendicular to up and forward); .L arms
	# (s = -1) tilt to the left, .R arms to the right, so the hands stay apart
	var fwd := (to_skel * get_parent_node_3d_forward()).normalized()
	var side := fwd.cross(up).normalized()
	var ph := shimmy_phase
	var t1 := smoothstep(0.0, 1.0, clampf(ph * 3.0, 0.0, 1.0))               # lead hand reaches
	var t2 := smoothstep(0.0, 1.0, clampf((ph - 1.0 / 3.0) * 3.0, 0.0, 1.0)) # body moves
	var t3 := smoothstep(0.0, 1.0, clampf((ph - 2.0 / 3.0) * 3.0, 0.0, 1.0)) # trail hand follows
	for ids in _ids:
		var s: float = ids[3]
		var tilt := spread
		var lift := 0.0
		if shimmy_dir != 0.0 and ph > 0.0:
			if s == shimmy_dir:       # lead hand: out, then the body catches up with it
				tilt += REACH * (t1 - t2)
				lift = sin(clampf(ph * 3.0, 0.0, 1.0) * PI)
			else:                     # trailing hand: stays on the ledge while the body moves away, then follows
				tilt += REACH * (t2 - t3)
				lift = sin(clampf((ph - 2.0 / 3.0) * 3.0, 0.0, 1.0) * PI)
		var dir := up + side * s * tilt - fwd * 0.35 * lift
		if alternate:
			dir += up * sin(phase + (0.0 if s < 0.0 else PI)) * 0.35 + fwd * 0.15
		dir = dir.normalized()
		_aim(sk, ids[0], ids[1], dir)
		_aim(sk, ids[1], ids[2], dir)
	if legs:
		# legs hang against the wall, swing a little with each step, knees slightly bent
		for ids in _leg_ids:
			var s: float = ids[3]
			var sway := sin(ph * PI) * shimmy_dir * 0.18
			var kick := sin(ph * TAU + (0.0 if s < 0.0 else PI)) * 0.12 * absf(shimmy_dir)
			var thigh := (-up + fwd * (0.12 + kick) + side * (sway + s * 0.06)).normalized()
			var shin := (-up + fwd * (0.02 + kick * 0.5) + side * sway * 1.3).normalized()
			_aim(sk, ids[0], ids[1], thigh)
			_aim(sk, ids[1], ids[2], shin)


func _grip(sk: Skeleton3D) -> void:
	var inv := sk.global_transform.affine_inverse()
	var fwd := (sk.global_basis.orthonormalized().inverse() * get_parent_node_3d_forward()).normalized()
	var up := Vector3.UP
	var side := fwd.cross(up).normalized()
	# lean the upper body towards the bars until both grips are in reach (a quad's bars are
	# further forward than straight arms from an upright back)
	var spine := sk.find_bone("DEF-spine.001")
	if spine >= 0:
		var pivot := sk.get_bone_global_pose(spine).origin
		var reach := 0.0
		var sh := Vector3.ZERO
		for ids in _ids:
			reach += sk.get_bone_global_pose(ids[0]).origin.distance_to(sk.get_bone_global_pose(ids[1]).origin) \
				+ sk.get_bone_global_pose(ids[1]).origin.distance_to(sk.get_bone_global_pose(ids[2]).origin)
			sh += sk.get_bone_global_pose(ids[0]).origin
		reach = reach / _ids.size() * 0.93
		sh /= _ids.size()
		var gm: Vector3 = inv * ((grips[0] + grips[1]) * 0.5)
		var g0: Vector3 = inv * grips[0]
		var g1: Vector3 = inv * grips[1]
		var half_spread := g0.distance_to(g1) * 0.5
		# smallest lean (either way) that brings the grips in reach, else the closest one
		var best_a := 0.0
		var best_d := INF
		for k in 17:
			var found := false
			for sgn: float in [-1.0, 1.0]:
				var ang := sgn * 0.045 * k
				var p := pivot + Quaternion(side, ang) * (sh - pivot)
				var d := sqrt(maxf(0.0, p.distance_squared_to(gm) - half_spread * half_spread * 0.5))
				if d < best_d:
					best_d = d
					best_a = ang
				found = found or d <= reach
			if found:
				break
		if absf(best_a) > 1e-4:
			var gp := sk.get_bone_global_pose(spine)
			var parent := sk.get_bone_parent(spine)
			var pb := sk.get_bone_global_pose(parent).basis if parent >= 0 else Basis()
			var nb := Basis(Quaternion(side, best_a)) * gp.basis
			sk.set_bone_pose_rotation(spine, (pb.inverse() * nb).get_rotation_quaternion())
	for ids in _ids:
		var s: float = ids[3]
		var target: Vector3 = inv * (grips[0] if s < 0.0 else grips[1])
		var S := sk.get_bone_global_pose(ids[0]).origin
		var E := sk.get_bone_global_pose(ids[1]).origin
		var H := sk.get_bone_global_pose(ids[2]).origin
		var a := S.distance_to(E)
		var b := E.distance_to(H)
		var to := target - S
		var d := clampf(to.length(), 0.05, a + b - 0.002)
		var dir := to.normalized()
		var hint := side * s * 0.7 - up
		var perp := hint - dir * hint.dot(dir)
		perp = perp.normalized() if perp.length() > 1e-4 else -up
		var x := (a * a - b * b + d * d) / (2.0 * d)
		var h := sqrt(maxf(0.0, a * a - x * x))
		var elbow := S + dir * x + perp * h
		_aim(sk, ids[0], ids[1], (elbow - S).normalized())
		var e2 := sk.get_bone_global_pose(ids[1]).origin
		_aim(sk, ids[1], ids[2], (target - e2).normalized())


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
