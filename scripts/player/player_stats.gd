class_name PlayerStats
extends Node
## What the GTA HUD shows: health, armour, money, wanted level and the equipped weapon.
## Armour soaks up damage first, except drowning and falls (as in GTA).

signal health_changed(value: float, delta: float)
signal armor_changed(value: float)
signal money_changed(value: int)
signal wanted_changed(level: int)
signal weapon_changed(id: String)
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
	weapon = id
	weapon_changed.emit(id)


func is_dead() -> bool:
	return health <= 0.0


## Back to life after WASTED (GTA: hospital bill).
func revive(bill := 100) -> void:
	set_health(MAX_HEALTH)
	set_money(money - bill)
	set_wanted(0)
