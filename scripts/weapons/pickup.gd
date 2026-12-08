class_name Pickup
extends Area3D
## GTA pickups: a weapon (with its ammo), a heart (health), body armour or a wad of cash,
## turning slowly and bobbing above two neon rings on the ground that turn the other way
## (Vice City), coloured by kind. Walk through one to take it. Health and armour are
## left alone when already full (as in GTA). Weapons, health and armour come back after
## `respawn` seconds; dropped cash is one-off and disappears after a minute.

const SPIN := 1.6
const BOB := 0.06
const HEIGHT := 0.75
const FAR := 90.0               # further from the player than this: not animated

var kind := "pistol"            # a weapon id, "health", "armor" or "cash"
var amount := 0                 # rounds, health, armour or escudos (0: the default)
var respawn := 45.0             # 0: one-off
var lifetime := 0.0             # >0: removed after this long if nobody takes it

var _model: Node3D
var _rings: Array[MeshInstance3D] = []
var _t := 0.0
var _hidden := 0.0


static func make(kind_id: String, amount_v := 0, respawn_s := 45.0) -> Pickup:
	var p := Pickup.new()
	p.kind = kind_id
	p.amount = amount_v
	p.respawn = respawn_s
	p.name = "Pickup_" + kind_id
	return p


## A dead pedestrian's money, where they fell.
static func drop_cash(parent: Node, at: Vector3, escudos: int) -> Pickup:
	var p := make("cash", escudos, 0.0)
	p.lifetime = 60.0
	parent.add_child(p)
	p.global_position = at
	return p


func _ready() -> void:
	add_to_group("pickups")
	collision_layer = 0
	collision_mask = 2                  # the player
	monitorable = false
	var cs := CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = 0.85
	cs.shape = sh
	cs.position.y = HEIGHT
	add_child(cs)
	if amount <= 0:
		amount = _default_amount()
	var holder := Node3D.new()
	holder.name = "Spin"
	add_child(holder)
	_model = holder
	var mi := WeaponModel.build(kind)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# guns side on, big enough to see from the street (GTA pickups are oversized)
	var big := {"pistol": 2.4, "smg": 2.2, "assault_rifle": 1.4, "lmg": 1.2, "sniper": 1.1,
		"grenade": 2.6, "molotov": 2.2, "bottle": 2.2, "rock": 2.8, "cash": 1.8}
	mi.scale = Vector3.ONE * float(big.get(kind, 1.0))
	if WeaponCatalog.is_gun(kind):
		mi.rotation = Vector3(0, PI * 0.5, 0)
	holder.add_child(mi)
	var col := _ring_colour()
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = col
	for i in 2:
		var ring := WeaponModel.build("ring")
		ring.material_override = m
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ring.scale = Vector3.ONE * (1.25 if i == 0 else 0.85)
		ring.position.y = 0.04 + 0.02 * i
		add_child(ring)
		_rings.append(ring)
	body_entered.connect(_on_body)
	_settle.call_deferred()


func _default_amount() -> int:
	match kind:
		"health":
			return 100
		"armor":
			return 100
		"cash":
			return 20
	return int(WeaponCatalog.get_spec(kind).get("pickup", 0))


## Drop onto whatever is below (a sidewalk, a roof, a crate).
func _settle() -> void:
	if not is_inside_tree():
		return
	await get_tree().physics_frame
	var from := global_position + Vector3.UP * 2.0
	var r := get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 60.0, 1 | 8))
	if not r.is_empty():
		global_position.y = (r.position as Vector3).y


func _process(delta: float) -> void:
	_t += delta
	if lifetime > 0.0 and _t > lifetime:
		queue_free()
		return
	if _hidden > 0.0:
		_hidden -= delta
		if _hidden <= 0.0:
			_show(true)
		return
	if Vehicle.focus and is_instance_valid(Vehicle.focus) \
			and global_position.distance_squared_to(Vehicle.focus.global_position) > FAR * FAR:
		return
	_model.rotation.y = _t * SPIN
	_model.position.y = HEIGHT + sin(_t * 2.2) * BOB
	_rings[0].rotation.y = -_t * 1.3
	_rings[1].rotation.y = _t * 2.1
	var glow := 0.75 + 0.25 * sin(_t * 4.0)
	(_rings[0].material_override as StandardMaterial3D).albedo_color.a = glow


func _on_body(body: Node3D) -> void:
	if _hidden > 0.0 or not (body is Player):
		return
	var p := body as Player
	if p.stats.is_dead() or not _give(p):
		return
	if p.gun:
		p.gun.play_pickup(kind == "cash")
	if respawn > 0.0:
		_hidden = respawn
		_show(false)
	else:
		queue_free()


## Applies the pickup. False when it is no use (full health, full armour): it stays.
func _give(p: Player) -> bool:
	var st := p.stats
	match kind:
		"health":
			if st.health >= st.MAX_HEALTH:
				return false
			st.heal(amount)
		"armor":
			if st.armor >= st.MAX_ARMOR:
				return false
			st.set_armor(st.armor + amount)
		"cash":
			st.add_money(amount)
		_:
			st.give_weapon(kind, amount)
	return true


## Re-check for the player standing on it when it comes back.
func _show(on: bool) -> void:
	_model.visible = on
	for r in _rings:
		r.visible = on
	if on:
		for b in get_overlapping_bodies():
			_on_body(b)


func is_available() -> bool:
	return _hidden <= 0.0


func _ring_colour() -> Color:
	match kind:
		"health":
			return Color(1.0, 0.2, 0.25, 0.9)
		"armor":
			return Color(0.25, 0.45, 1.0, 0.9)
		"cash":
			return Color(0.3, 1.0, 0.35, 0.9)
	if WeaponCatalog.is_thrown(kind):
		return Color(1.0, 0.6, 0.15, 0.9)
	return Color(0.2, 0.85, 1.0, 0.9)
