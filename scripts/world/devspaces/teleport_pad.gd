class_name TeleportPad
extends Area3D
## A teleport pad linking the gym, zoo, museum and town. Standing on it shows the help box
## ("Press F to teleport to the ZOO"); F sends the player to `target`, facing `target_yaw`.
## The landing spot is checked when used: if something stands there (a parked car, a crate,
## an exhibit), the nearest clear patch of ground around it is used instead.
## Each destination has its own colour: the pad's ring, its light column and its sign.

const COLORS := {
	"gym": Color(1.0, 0.62, 0.18),
	"zoo": Color(0.35, 0.92, 0.35),
	"museum": Color(0.74, 0.45, 1.0),
	"range": Color(1.0, 0.3, 0.25),
	"town": Color(0.3, 0.72, 1.0),
}
const NAMES := {"gym": "GYM", "zoo": "ZOO", "museum": "MUSEUM", "range": "SHOOTING RANGE", "town": "TOWN"}
const BLOCK_MASK := 1 | 4 | 8 | 32     # world, vehicles, props, people

@export var target := Vector3.ZERO
@export var target_yaw := 0.0
@export var dest := ""


static func color_of(d: String) -> Color:
	return COLORS.get(d, Color(0.6, 0.95, 1.0))


func _ready() -> void:
	body_entered.connect(_on_enter)
	body_exited.connect(_on_exit)


func prompt() -> String:
	return "Press F to teleport to the %s" % NAMES.get(dest, dest.to_upper())


func use(p: Player) -> bool:
	var at := clear_spot(get_world_3d().direct_space_state, target)
	p.teleport(at, target_yaw)
	if p.interactable == self:
		p.interactable = null
	return true


func _on_enter(body: Node) -> void:
	if body is Player:
		(body as Player).interactable = self


func _on_exit(body: Node) -> void:
	if body is Player and (body as Player).interactable == self:
		(body as Player).interactable = null


## `want` if a standing person fits there, otherwise the nearest spot on a ring around it that
## has ground under it and nothing in the way.
static func clear_spot(space: PhysicsDirectSpaceState3D, want: Vector3) -> Vector3:
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.45
	capsule.height = 1.8
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = capsule
	q.collision_mask = BLOCK_MASK
	for ring in 7:
		var n := 1 if ring == 0 else 8 + ring * 2
		for k in n:
			var a := TAU * float(k) / float(n) + ring * 0.4
			var p := want + Vector3(cos(a), 0, sin(a)) * (ring * 1.3)
			var ray := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 2.5, p + Vector3.DOWN * 4.0, 1)
			var hit := space.intersect_ray(ray)
			if hit.is_empty() or (hit.normal as Vector3).y < 0.8:
				continue
			var ground: Vector3 = hit.position
			if absf(ground.y - want.y) > 2.0:
				continue
			q.transform = Transform3D(Basis(), ground + Vector3.UP * 1.0)
			if space.intersect_shape(q, 1).is_empty():
				return ground + Vector3.UP * 0.15
	return want
