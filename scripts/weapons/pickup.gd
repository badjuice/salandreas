class_name Pickup
extends Area3D
## GTA pickups: a weapon (with its ammo), a heart (health), body armour or a wad of cash,
## turning slowly and bobbing inside neon rings that always face the camera (Vice City),
## coloured by kind: two rings coming and going in turn round weapons, health and armour, one
## steady ring round cash.
## Walk through one to take it. Health and armour are
## left alone when already full (as in GTA). Weapons, health and armour come back after
## `respawn` seconds; dropped cash is one-off and disappears after a minute.

const SPIN := 0.9                 # rad/s: a slow, showy turn
const BOB := 0.06
const HEIGHT := 1.0
const FAR := 90.0               # further from the player than this: not animated
const RING_SIZE := 1.5          # metres across the ring billboards
const GLOW_SHADER := preload("res://shaders/pickup_glow.gdshader")
## The rings' blink (Vice City): each is on for 60 % of every BLINK seconds, the inner one
## half a beat behind the outer, so they come and go in turn.
const BLINK := 1.9
const BLINK_FADE := 0.1          # share of the beat a fade takes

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
	p.reset_physics_interpolation()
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
	var big := {"pistol": 2.4, "smg": 2.2, "assault_rifle": 1.4, "lmg": 1.2, "sniper": 1.1, "boca_bedj_pistol": 2.3, "boca_bedj_shotgun": 1.3,
		"grenade": 2.6, "molotov": 2.2, "bottle": 2.2, "rock": 2.0, "cash": 1.8}
	mi.scale = Vector3.ONE * float(big.get(kind, 1.0))
	if WeaponCatalog.is_gun(kind):
		mi.rotation = Vector3(0, PI * 0.5, 0)
	holder.add_child(mi)
	# the neon rings round the item, always facing the camera (Vice City): two that come and
	# go in turn under weapons, health and armour, one steady ring round cash
	var n_rings := 1 if kind == "cash" else 2
	for i in n_rings:
		var ring := MeshInstance3D.new()
		ring.name = "Ring%d" % i
		var q := QuadMesh.new()
		q.size = Vector2.ONE * RING_SIZE
		ring.mesh = q
		var m := ShaderMaterial.new()
		m.shader = GLOW_SHADER
		m.set_shader_parameter("color", _ring_colour())
		m.set_shader_parameter("radius", 0.86 if i == 0 else 0.66)
		m.set_shader_parameter("strength", 0.6 if kind == "cash" else 1.0)
		ring.material_override = m
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ring.position.y = HEIGHT
		add_child(ring)
		_rings.append(ring)
	body_entered.connect(_on_body)
	body_exited.connect(_on_leave)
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
	_model.position.y = HEIGHT + sin(_t * 1.4) * BOB
	if kind != "cash":
		for i in _rings.size():
			var lv := ring_level(i, _t)
			_rings[i].visible = lv > 0.01
			(_rings[i].material_override as ShaderMaterial).set_shader_parameter("strength", lv)


## Whether ring i (0 outer, 1 inner) shows at time t: outer alone, both, inner alone, none.
static func ring_on(i: int, t: float) -> bool:
	return ring_level(i, t) > 0.5


## Brightness of ring i at time t (0..1): on for 60 % of the beat, with a short soft fade in
## and out (BLINK_FADE of the beat each way).
static func ring_level(i: int, t: float) -> float:
	var k := fposmod(t / BLINK - i * 0.3, 1.0)
	if k > 0.8:
		k -= 1.0                       # just before the beat: fading in
	var h := BLINK_FADE * 0.5
	return minf(smoothstep(-h, h, k), 1.0 - smoothstep(0.6 - h, 0.6 + h, k))


func _on_body(body: Node3D) -> void:
	if _hidden > 0.0 or not (body is Player):
		return
	var p := body as Player
	if p.stats.is_dead():
		return
	# another weapon of this class carried: it has to be swapped (F), not just taken
	if _swap_for(p) != "":
		p.interactable = self
		return
	if not _give(p):
		return
	_taken(p)


func _taken(p: Player) -> void:
	if p.gun:
		p.gun.play_pickup(kind == "cash")
	if respawn > 0.0:
		_hidden = respawn
		_show(false)
	else:
		queue_free()


func _on_leave(body: Node3D) -> void:
	if body is Player and (body as Player).interactable == self:
		(body as Player).interactable = null


## The weapon the player would have to give up for this one ("" when there's none).
func _swap_for(p: Player) -> String:
	if not WeaponCatalog.WEAPONS.has(kind):
		return ""
	var other := p.stats.holder_of_class(kind)
	return other if other != kind else ""


func prompt() -> String:
	var p := get_tree().get_first_node_in_group("player") as Player
	var other := _swap_for(p) if p else ""
	if other == "" or _hidden > 0.0:
		return ""
	return "Press F to swap the %s for the %s" % [WeaponCatalog.title(other), WeaponCatalog.title(kind)]


## F at a pickup of the class you already carry: yours drops (with what's left in it), this
## one is taken.
func use(p: Player) -> bool:
	var other := _swap_for(p)
	if other == "" or _hidden > 0.0:
		return false
	var left := p.stats.total_ammo(other)
	var was := p.stats.weapon
	_give(p)
	if was == other:
		p.stats.set_weapon(kind)
	if left > 0 or WeaponCatalog.is_melee_weapon(other):
		var d := Pickup.make(other, maxi(left, 1), 0.0)
		d.lifetime = 120.0
		get_parent().add_child(d)
		# behind the player, out of reach of the pickup sphere (no prompt to swap straight back)
		var back := p.model.global_basis.z
		back.y = 0.0
		d.global_position = p.global_position + back.normalized() * 2.2
	if p.interactable == self:
		p.interactable = null
	_taken(p)
	return true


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
