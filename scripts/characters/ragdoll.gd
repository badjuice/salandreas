class_name Ragdoll
extends RefCounted
## Physical ragdoll for the UAL mannequin (player and pedestrians), built at runtime under the
## Skeleton3D: a PhysicalBoneSimulator3D with 11 capsule bodies (hips, two spine bodies,
## head, upper and lower arms and legs), cone joints at hips/shoulders/neck, hinges at knees
## and elbows. start() lets go of the animation and throws the body with an impulse; the
## owner reads settled() and hips() to know when and where to get up, then stop().

const LAYER := 1 << 4                 # physics layer 5: ragdoll bodies
const MASK := 1 | 4 | 8 | LAYER       # world, vehicles, props, and other ragdoll bodies (own
                                      # limbs too: they don't pass through each other)

## bone, capsule radius, child bone (sets the length) or a fixed length, joint
const BONES := [
	["DEF-hips", 0.13, "DEF-spine.001", "cone"],
	["DEF-spine.001", 0.13, "DEF-spine.003", "cone"],
	["DEF-spine.003", 0.14, "DEF-neck", "cone"],
	["DEF-head", 0.11, 0.24, "cone"],
	["DEF-upper_arm.L", 0.065, "DEF-forearm.L", "cone"],
	["DEF-forearm.L", 0.058, "DEF-hand.L", "hinge"],
	["DEF-upper_arm.R", 0.065, "DEF-forearm.R", "cone"],
	["DEF-forearm.R", 0.058, "DEF-hand.R", "hinge"],
	["DEF-thigh.L", 0.092, "DEF-shin.L", "cone"],
	["DEF-shin.L", 0.075, "DEF-foot.L", "hinge"],
	["DEF-thigh.R", 0.092, "DEF-shin.R", "cone"],
	["DEF-shin.R", 0.075, "DEF-foot.R", "hinge"],
	# hands and feet (after the others: bodies[0..3] are hips, spine, chest, head)
	["DEF-hand.L", 0.045, 0.16, "cone"],
	["DEF-hand.R", 0.045, 0.16, "cone"],
	["DEF-foot.L", 0.05, "DEF-toe.L", "hinge"],
	["DEF-foot.R", 0.05, "DEF-toe.R", "hinge"],
]
## Bodies that overlap in the rest pose without a joint between them: no collision.
const NO_COLLIDE := [["DEF-thigh.L", "DEF-thigh.R"], ["DEF-upper_arm.L", "DEF-spine.001"],
	["DEF-upper_arm.R", "DEF-spine.001"], ["DEF-head", "DEF-spine.003"]]

var skeleton: Skeleton3D
var sim: PhysicalBoneSimulator3D
var bodies: Array[PhysicalBone3D] = []
var active := false
var _t := 0.0


## The character capsules (layer 2) are not in MASK, so the ragdoll never fights its owner.
static func create(skel: Skeleton3D) -> Ragdoll:
	var r := Ragdoll.new()
	r.skeleton = skel
	r._build()
	return r


func _build() -> void:
	sim = PhysicalBoneSimulator3D.new()
	sim.name = "Ragdoll"
	skeleton.add_child(sim)
	var rest_scale := skeleton.global_basis.get_scale().x
	for spec: Array in BONES:
		var bi := skeleton.find_bone(spec[0])
		if bi < 0:
			continue
		var length := 0.25
		if spec[2] is String:
			var ci := skeleton.find_bone(spec[2])
			if ci >= 0:
				length = skeleton.get_bone_global_rest(bi).origin.distance_to(skeleton.get_bone_global_rest(ci).origin)
		else:
			length = float(spec[2]) / maxf(rest_scale, 1e-3)
		var pb := PhysicalBone3D.new()
		pb.name = "PB_" + String(spec[0]).trim_prefix("DEF-")
		pb.bone_name = spec[0]
		pb.collision_layer = LAYER
		pb.collision_mask = MASK
		pb.mass = 8.0 if bodies.is_empty() else (5.0 if "spine" in spec[0] else (1.0 if ("hand" in spec[0] or "foot" in spec[0]) else 2.5))
		pb.friction = 0.8
		pb.linear_damp = 0.15
		pb.angular_damp = 1.2
		var cs := CollisionShape3D.new()
		var cap := CapsuleShape3D.new()
		var r: float = spec[1] / maxf(rest_scale, 1e-3)
		cap.radius = r
		cap.height = maxf(length, r * 2.0 + 0.01)
		cs.shape = cap
		pb.add_child(cs)
		# the body sits at the middle of the bone (rigify bones point along +Y), the joint at
		# the bone's head where it meets its parent
		pb.body_offset = Transform3D(Basis(), Vector3(0, -length * 0.5, 0))
		pb.joint_offset = Transform3D(Basis(), Vector3(0, -length * 0.5, 0))
		match String(spec[3]):
			"hinge":
				pb.joint_type = PhysicalBone3D.JOINT_TYPE_HINGE
				pb.set("joint_constraints/angular_limit_enabled", true)
				var foot := "foot" in String(spec[0])
				pb.set("joint_constraints/angular_limit_upper", 30.0 if foot else 0.0)
				pb.set("joint_constraints/angular_limit_lower", -40.0 if foot else -140.0)
			_:
				pb.joint_type = PhysicalBone3D.JOINT_TYPE_CONE
				pb.set("joint_constraints/swing_span", 50.0)
				pb.set("joint_constraints/twist_span", 30.0)
		sim.add_child(pb)
		bodies.append(pb)
	# each body ignores the one it hangs from (they overlap at the joint) and the NO_COLLIDE
	# pairs; everything else collides, so limbs don't pass through the body or each other
	var by_bone := {}
	for b in bodies:
		by_bone[skeleton.find_bone(b.bone_name)] = b
	for b in bodies:
		var p := skeleton.get_bone_parent(skeleton.find_bone(b.bone_name))
		while p >= 0 and not by_bone.has(p):
			p = skeleton.get_bone_parent(p)
		if p >= 0:
			b.add_collision_exception_with(by_bone[p])
	for pair: Array in NO_COLLIDE:
		var a := skeleton.find_bone(pair[0])
		var c := skeleton.find_bone(pair[1])
		if by_bone.has(a) and by_bone.has(c):
			(by_bone[a] as PhysicalBone3D).add_collision_exception_with(by_bone[c])
	sim.active = false
	sim.influence = 0.0


## Let go: the animation pose becomes the starting pose, every body gets `velocity` plus a
## push at `point` (world) of `impulse`.
func start(velocity: Vector3, impulse := Vector3.ZERO, point := Vector3.INF) -> void:
	if active:
		push(impulse, point)
		return
	active = true
	_t = 0.0
	sim.active = true
	sim.influence = 1.0
	sim.physical_bones_start_simulation()
	for b in bodies:
		b.linear_velocity = velocity
		b.angular_velocity = Vector3(randf_range(-2, 2), randf_range(-2, 2), randf_range(-2, 2))
	push(impulse, point)


func push(impulse: Vector3, point := Vector3.INF) -> void:
	if impulse == Vector3.ZERO or bodies.is_empty():
		return
	var best: PhysicalBone3D = bodies[0]
	if point != Vector3.INF:
		var bd := INF
		for b in bodies:
			var d := b.global_position.distance_to(point)
			if d < bd:
				bd = d
				best = b
	best.apply_central_impulse(impulse * 0.6)
	for b in bodies:
		b.apply_central_impulse(impulse * 0.4 / bodies.size())


func stop() -> void:
	if not active:
		return
	active = false
	sim.physical_bones_stop_simulation()
	sim.influence = 0.0
	sim.active = false


func tick(delta: float) -> void:
	if active:
		_t += delta


## Time since start().
func time() -> float:
	return _t


## True once the body has come to rest (or after a long time, so nobody lies there forever).
func settled() -> bool:
	if not active:
		return true
	if _t < 0.8:
		return false
	if _t > 6.0:
		return true
	for b in bodies:
		if b.linear_velocity.length() > 0.35:
			return false
	return true


func hips() -> Vector3:
	return bodies[0].global_position if not bodies.is_empty() else skeleton.global_position


## Lying face up (the chest's forward axis points at the sky) or face down.
func face_up() -> bool:
	if bodies.size() < 3:
		return true
	return bodies[2].global_basis.z.y > 0.0
