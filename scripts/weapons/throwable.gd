class_name Throwable
extends RigidBody3D
## Something the player threw, flying, tumbling and bouncing for real:
##   grenade  bounces and rolls, goes off `fuse` seconds after the throw (Explosion)
##   molotov  breaks on whatever it hits first and sets the ground alight (FirePatch);
##            its rag burns in flight
##   bottle   breaks into green glass on the first thing it hits; hurts someone it hits
##   rock     a calçada stone: hurts by how fast it was going, then lies there for a while

const MASK := 1 | 4 | 8 | 16 | 32       # world, vehicles, props, ragdolls, pedestrians
const STONE_LIFE := 30.0

var kind := "grenade"
var thrower: Node3D

var _spec := {}
var _fuse := -1.0
var _t := 0.0
var _done := false                   # broken, gone off, or (a stone) already hurt someone
var _last_vel := Vector3.ZERO
var _flame: CPUParticles3D


static func launch(parent: Node, id: String, from: Vector3, vel: Vector3, by: Node3D) -> Throwable:
	var t := Throwable.new()
	t.kind = id
	t.thrower = by
	t.name = "Thrown_" + id
	parent.add_child(t)
	t.global_position = from
	t.reset_physics_interpolation()
	t.linear_velocity = vel
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	t.angular_velocity = Vector3(rng.randf_range(-12, 12), rng.randf_range(-6, 6), rng.randf_range(-12, 12))
	return t


func _ready() -> void:
	_spec = WeaponCatalog.get_spec(kind)
	collision_layer = 8
	collision_mask = MASK
	mass = float(_spec.get("mass", 0.5))
	continuous_cd = true
	contact_monitor = true
	max_contacts_reported = 4
	var pm := PhysicsMaterial.new()
	pm.bounce = 0.35 if kind == "grenade" else 0.15
	pm.friction = 0.8
	physics_material_override = pm
	var cs := CollisionShape3D.new()
	if kind == "rock":
		var b := BoxShape3D.new()
		b.size = WeaponModel.ROCK_SIZE * 0.92
		cs.shape = b
	else:
		var sp := SphereShape3D.new()
		sp.radius = 0.045
		cs.shape = sp
		cs.position.y = 0.03
	add_child(cs)
	var mi := WeaponModel.build(kind)
	add_child(mi)
	if thrower is PhysicsBody3D:
		add_collision_exception_with(thrower)
	if kind == "grenade":
		_fuse = float(_spec.fuse)
	if kind == "molotov":
		_flame = FirePatch.flame_particles(0.35, 18, 0.06)
		_flame.position = Vector3(0, 0.23, 0)
		add_child(_flame)
	body_entered.connect(_on_hit)


func _physics_process(delta: float) -> void:
	_t += delta
	_last_vel = linear_velocity
	if _fuse > 0.0:
		_fuse -= delta
		if _fuse <= 0.0 and not _done:
			_done = true
			Explosion.explode(get_parent(), global_position + Vector3.UP * 0.1, float(_spec.radius), float(_spec.damage), thrower)
			queue_free()
			return
	if kind == "rock" and _t > STONE_LIFE:
		queue_free()
	# into the sea: a bottle or molotov just sinks (and goes out), a grenade still goes off
	if global_position.y < -50.0:
		queue_free()


func _on_hit(body: Node) -> void:
	if _done or _t < 0.03:
		return
	var speed := _last_vel.length()
	var target := Gunplay.hittable(body)
	match kind:
		"bottle", "molotov":
			_done = true
			if target and target != thrower:
				target.call("take_hit", float(_spec.damage) * (2.0 if kind == "bottle" else 1.0), thrower, "bottle")
			_shatter()
		"rock":
			if speed > 5.0 and target and target != thrower:
				_done = true
				target.call("take_hit", float(_spec.damage) * clampf(speed / 14.0, 0.5, 1.6), thrower, "rock")
		"grenade":
			pass


## Glass everywhere; a molotov lights the ground where it broke.
func _shatter() -> void:
	var pos := global_position
	var parent := get_parent()
	Explosion.debris(parent, pos, Color(0.3, 0.62, 0.34, 0.85), 18, 3.0)
	GunSound.play_at(parent, pos, "glass", -2.0)
	if kind == "molotov":
		FirePatch.ignite(parent, pos, float(_spec.radius), float(_spec.damage), float(_spec.burn), thrower)
	queue_free()
