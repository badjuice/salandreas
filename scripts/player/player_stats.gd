class_name PlayerStats
extends Node
## What the GTA HUD shows: health, armour, money, wanted level and the equipped weapon.
## Armour soaks up damage first, except drowning and falls (as in GTA).

signal health_changed(value: float, delta: float)
signal armor_changed(value: float)
signal money_changed(value: int)
signal wanted_changed(level: int)
signal weapon_changed(id: String)
signal ammo_changed(id: String)
signal died

const MAX_HEALTH := 100.0
const MAX_ARMOR := 100.0
const MAX_WANTED := 5
const MAX_MONEY := 99999999
## Damage kinds that go straight to health.
const BYPASS_ARMOR := ["drown", "fall"]

var health := MAX_HEALTH
var armor := 0.0
var money := 500
var wanted := 0
var weapon := "fists"
var god_mode := false     # dev menu
var infinite_ammo := false   # dev menu
## Weapons carried: id -> {"clip": rounds in the gun, "ammo": rounds in reserve}. Fists always.
var arsenal := {"fists": {"clip": 0, "ammo": 0}}


func damage(amount: float, kind := "") -> void:
	if amount <= 0.0 or is_dead() or god_mode:
		return
	if armor > 0.0 and not kind in BYPASS_ARMOR:
		var soak := minf(armor, amount)
		set_armor(armor - soak)
		amount -= soak
	if amount > 0.0:
		set_health(health - amount)


func heal(amount: float) -> void:
	set_health(health + amount)


func set_health(v: float) -> void:
	var was := health
	health = clampf(v, 0.0, MAX_HEALTH)
	if health < 1.0:
		health = 0.0          # GTA: under 1 HP is dead (an empty-looking bar never leaves you alive)
	if health != was:
		health_changed.emit(health, health - was)
		if health <= 0.0 and was > 0.0:
			died.emit()


func set_armor(v: float) -> void:
	armor = clampf(v, 0.0, MAX_ARMOR)
	armor_changed.emit(armor)


func add_money(v: int) -> void:
	set_money(money + v)


func set_money(v: int) -> void:
	money = clampi(v, 0, MAX_MONEY)
	money_changed.emit(money)


func set_wanted(level: int) -> void:
	level = clampi(level, 0, MAX_WANTED)
	if level != wanted:
		wanted = level
		wanted_changed.emit(wanted)


func set_weapon(id: String) -> void:
	if not arsenal.has(id):
		return
	weapon = id
	weapon_changed.emit(id)


func has_weapon(id: String) -> bool:
	return arsenal.has(id)


## The weapon carried in the same class as `id` ("" if none). Fists never count.
func holder_of_class(id: String) -> String:
	var c := WeaponCatalog.class_of(id)
	if c == "hand":
		return ""
	for w: String in arsenal:
		if w != "fists" and WeaponCatalog.class_of(w) == c:
			return w
	return ""


## The weapon carried in a class ("hand" is always the fists), "" if none.
func in_class(c: String) -> String:
	if c == "hand":
		return "fists"
	for w: String in arsenal:
		if w != "fists" and WeaponCatalog.class_of(w) == c:
			return w
	return ""


## Rounds (or items) carried of a weapon, clip and spare together (what a dropped one holds).
func total_ammo(id: String) -> int:
	var a: Dictionary = arsenal.get(id, {})
	return int(a.get("clip", 0)) + int(a.get("ammo", 0))


## A pickup or the dev menu: the weapon (if new) plus `rounds` into the reserve (for thrown
## weapons: how many), the clip topped up from it. Switches to the gun when holding nothing better than fists (as in GTA).
func give_weapon(id: String, rounds: int) -> void:
	if not WeaponCatalog.WEAPONS.has(id):
		return
	# one weapon a class (GTA SA slots): another one of the class goes (pickups ask first,
	# see Pickup; this is the dev menu, scripts and the swap itself)
	var other := holder_of_class(id)
	if other != "" and other != id:
		arsenal.erase(other)
		if weapon == other:
			weapon = "fists"
	if not arsenal.has(id):
		arsenal[id] = {"clip": 0, "ammo": 0}
	var cap := int(WeaponCatalog.get_spec(id).get("max", 9999))
	arsenal[id].ammo = mini(int(arsenal[id].ammo) + rounds, cap)
	if int(arsenal[id].clip) == 0:
		_fill_clip(id)
	ammo_changed.emit(id)
	if weapon == "fists":
		set_weapon(id)


func clip(id := "") -> int:
	return int(arsenal.get(weapon if id == "" else id, {}).get("clip", 0))


func reserve(id := "") -> int:
	return int(arsenal.get(weapon if id == "" else id, {}).get("ammo", 0))


## One round out of the clip of the current gun. False when it is empty.
func take_round() -> bool:
	var a: Dictionary = arsenal.get(weapon, {})
	if int(a.get("clip", 0)) <= 0:
		return false
	if not infinite_ammo:
		a.clip = int(a.clip) - 1
	ammo_changed.emit(weapon)
	return true


## One thing thrown (a grenade, a bottle...): out of the count; the last one leaves the hand
## empty and the fists come back (GTA). False when there is none.
func take_thrown() -> bool:
	var a: Dictionary = arsenal.get(weapon, {})
	if int(a.get("ammo", 0)) <= 0:
		return false
	if not infinite_ammo:
		a.ammo = int(a.ammo) - 1
	ammo_changed.emit(weapon)
	if int(a.ammo) <= 0:
		arsenal.erase(weapon)
		set_weapon("fists")
	return true


func can_reload() -> bool:
	var spec := WeaponCatalog.get_spec(weapon)
	return WeaponCatalog.is_gun(weapon) and clip() < int(spec.clip) and (reserve() > 0 or infinite_ammo)


func reload() -> void:
	_fill_clip(weapon)
	ammo_changed.emit(weapon)


func _fill_clip(id: String) -> void:
	var a: Dictionary = arsenal[id]
	var want := int(WeaponCatalog.get_spec(id).get("clip", 0)) - int(a.clip)
	var got := want if infinite_ammo else mini(want, int(a.ammo))
	a.clip = int(a.clip) + got
	if not infinite_ammo:
		a.ammo = int(a.ammo) - got


## Mouse wheel: the next (dir 1) or previous (-1) weapon carried, wrapping round.
func cycle_weapon(dir: int) -> void:
	var owned := WeaponCatalog.ordered().filter(func(id: String) -> bool: return arsenal.has(id))
	var i := owned.find(weapon)
	set_weapon(owned[posmod(i + dir, owned.size())])


## WASTED: the guns are lost (GTA SA's hospital keeps nothing).
func clear_weapons() -> void:
	arsenal = {"fists": {"clip": 0, "ammo": 0}}
	set_weapon("fists")


func is_dead() -> bool:
	return health <= 0.0


## Back to life after WASTED (GTA: hospital bill).
## The hospital bill: $100, but never more than half of what you have (GTA takes some, not all).
static func hospital_bill(cash: int) -> int:
	return mini(100, maxi(0, cash) / 2)


func revive(bill := -1) -> void:
	if bill < 0:
		bill = hospital_bill(money)
	set_health(MAX_HEALTH)
	set_money(money - bill)
	set_wanted(0)
	clear_weapons()
