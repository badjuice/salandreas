class_name RangePopper
extends Node3D
## Steel popper on the shooting range: a round plate on a stem that a hit knocks flat
## (away from the firing line, -x) with a clang of a flash, and that springs back up after
## UP_AFTER seconds.

const UP_AFTER := 2.0
const PLATE_R := 0.24
const STEM := 0.75

var down := false
var hits := 0
var _pivot: StaticBody3D
var _t := 0.0


static func make(mat: Material) -> RangePopper:
	var p := RangePopper.new()
	p._build(mat)
	return p


func _build(mat: Material) -> void:
	_pivot = StaticBody3D.new()
	_pivot.name = "Plate"
	_pivot.collision_layer = 1
	_pivot.collision_mask = 0
	_pivot.position.y = 0.12
	add_child(_pivot)
	var stem := MeshInstance3D.new()
	var sm := BoxMesh.new()
	sm.size = Vector3(0.04, STEM, 0.06)
	sm.material = mat
	stem.mesh = sm
	stem.position.y = STEM * 0.5
	_pivot.add_child(stem)
	var plate := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = PLATE_R
	pm.bottom_radius = PLATE_R
	pm.height = 0.03
	pm.radial_segments = 20
	pm.material = mat
	plate.mesh = pm
	plate.rotation.z = PI / 2.0          # face +x, towards the firing line
	plate.position.y = STEM + PLATE_R * 0.8
	_pivot.add_child(plate)
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(0.06, STEM + PLATE_R * 1.8, PLATE_R * 2.0)
	cs.shape = sh
	cs.position.y = sh.size.y * 0.5
	_pivot.add_child(cs)


func _ready() -> void:
	if _pivot == null:                     # loaded from the baked world
		_pivot = get_node_or_null("Plate") as StaticBody3D


func take_hit(_dmg: float, _by: Node = null, _kind := "") -> void:
	if down or _pivot == null:
		return
	down = true
	hits += 1
	_t = 0.0
	var tw := create_tween()
	tw.tween_property(_pivot, "rotation:z", PI * 0.46, 0.18).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(_pivot, "rotation:z", PI * 0.42, 0.08)
	tw.tween_property(_pivot, "rotation:z", PI * 0.46, 0.1)


func _process(delta: float) -> void:
	if not down:
		return
	_t += delta
	if _t >= UP_AFTER:
		down = false
		var tw := create_tween()
		tw.tween_property(_pivot, "rotation:z", 0.0, 0.35).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
