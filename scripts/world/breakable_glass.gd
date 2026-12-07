class_name BreakableGlass
extends StaticBody3D
## A pane of see-through glass that shatters when hit (punch, kick, a car) and is put back a
## long while later, once the player is well away and can't watch it reappear (GTA style).

const RESPAWN_AFTER := 120.0      # s
const RESPAWN_AWAY := 60.0        # m from the player
const CAR_BREAK_SPEED := 3.0      # m/s

@export var size := Vector3(2, 1, 0.06)

var broken := false
var _since := 0.0
var _mesh: MeshInstance3D
var _shape: CollisionShape3D
var _shards: CPUParticles3D

static var _mat: StandardMaterial3D
static var _shard_mat: StandardMaterial3D


static func glass_material() -> StandardMaterial3D:
	if _mat == null:
		_mat = StandardMaterial3D.new()
		_mat.albedo_color = Color(0.75, 0.88, 0.92, 0.12)
		_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mat.roughness = 0.05
		_mat.metallic_specular = 0.9
		_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _mat


## A pane `sz` big (x along `right`, y up, z thickness), bottom centre at `bottom`.
static func make(sz: Vector3, bottom: Vector3, right: Vector2) -> BreakableGlass:
	var g := BreakableGlass.new()
	g.size = sz
	g.name = "Glass"
	g.transform = Transform3D(Basis(Vector3.UP, atan2(-right.y, right.x)), bottom + Vector3.UP * sz.y * 0.5)
	return g


func _ready() -> void:
	collision_layer = 1
	collision_mask = 0
	_mesh = get_node_or_null("Pane")
	if _mesh == null:
		_mesh = MeshInstance3D.new()
		_mesh.name = "Pane"
		var bm := BoxMesh.new()
		bm.size = size
		bm.material = glass_material()
		_mesh.mesh = bm
		_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_mesh)
	_shape = get_node_or_null("Shape")
	if _shape == null:
		_shape = CollisionShape3D.new()
		_shape.name = "Shape"
		var bs := BoxShape3D.new()
		bs.size = size
		_shape.shape = bs
		add_child(_shape)
	set_process(false)


func take_hit(_damage: float, _by: Node, _kind: String) -> void:
	shatter()


func hit_by_vehicle(_v: Node, vel: Vector3) -> void:
	if vel.length() > CAR_BREAK_SPEED:
		shatter()


func shatter() -> void:
	if broken:
		return
	broken = true
	_since = 0.0
	_mesh.visible = false
	_shape.set_deferred("disabled", true)
	_burst()
	set_process(true)


func _burst() -> void:
	if _shards == null:
		_shards = CPUParticles3D.new()
		_shards.name = "Shards"
		_shards.one_shot = true
		_shards.emitting = false
		_shards.amount = 90
		_shards.lifetime = 1.6
		_shards.explosiveness = 0.95
		_shards.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		_shards.emission_box_extents = size * 0.5
		_shards.direction = Vector3(0, 0.3, 1)
		_shards.spread = 70.0
		_shards.initial_velocity_min = 1.0
		_shards.initial_velocity_max = 3.5
		_shards.gravity = Vector3(0, -9.8, 0)
		_shards.angular_velocity_min = -540.0
		_shards.angular_velocity_max = 540.0
		_shards.scale_amount_min = 0.5
		_shards.scale_amount_max = 1.4
		var q := QuadMesh.new()
		q.size = Vector2(0.07, 0.05)
		if _shard_mat == null:
			_shard_mat = StandardMaterial3D.new()
			_shard_mat.albedo_color = Color(0.85, 0.95, 1.0, 0.6)
			_shard_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			_shard_mat.metallic_specular = 1.0
			_shard_mat.roughness = 0.0
			_shard_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		q.material = _shard_mat
		_shards.mesh = q
		add_child(_shards)
	_shards.restart()


func _process(delta: float) -> void:
	_since += delta
	if _since < RESPAWN_AFTER:
		return
	var who := Vehicle.focus
	if who and is_instance_valid(who) and who.global_position.distance_to(global_position) < RESPAWN_AWAY:
		return
	broken = false
	_mesh.visible = true
	_shape.disabled = false
	set_process(false)
