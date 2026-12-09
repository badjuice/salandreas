class_name WeaponCatalog
extends RefCounted
## The weapons, GTA style. Guns have a clip that reloads from the reserve (the HUD shows
## "total-clip"); thrown weapons are a count (the HUD shows how many).
##   kind      "gun" or "thrown"
##   rate      seconds between shots (auto: held LMB keeps firing)
##   spread    degrees of cone when aimed and still; x1.3 when moving, x1.8 from the hip
##   pickup    rounds (or items) in a world pickup
##   max       most spare rounds (or items) carried; pickups top up to it
##   order     place on the weapon wheel and in the mouse-wheel cycle
##   walk      walking speed while aiming (heavy guns are slower)
## The sniper rifle is fired like any other gun (no scope): tight, slow, hard-hitting.
## Thrown: hold LMB to wind up (further), release to throw. `fuse` (grenade) is seconds after
## the throw; the molotov and the bottle break on impact; a calçada stone just hits.
##   class     GTA SA weapon slot: you carry one weapon of each class (another one of the same
##             class has to be swapped for it, E at the pickup, dropping the one you had)
##   color     its tile colour on the HUD and the wheel (tells apart weapons of one class)
## Melee (the nightstick): `damage` a swing, `reach` metres, `rate` seconds a swing.
##   near/far  damage falloff (metres): full damage up to `near`, down to FAR_DAMAGE of it at
##             `far` and beyond (the Boca Bedj: deadly across a room, harmless across a street)
##   smoke     a puff of dirty powder smoke out of the muzzle with each shot
##   casings   false: nothing flies out when it fires (single shots, the shell is pulled by hand)
## The Boca Bedj ("old mouth" in Kriolu: the island's homemade guns) are pipes, planks, wire
## and tape: one round at a time, a slow reload, rusty, loud and smoky.

## The classes in wheel order (clockwise from the top), GTA SA slots.
const CLASSES := ["hand", "melee", "handgun", "shotgun", "smg", "rifle", "heavy", "sniper", "thrown"]
const FAR_DAMAGE := 0.1
const CLASS_NAMES := {"hand": "Hand", "melee": "Melee", "handgun": "Handgun", "shotgun": "Shotgun", "smg": "SMG",
	"rifle": "Rifle", "heavy": "Heavy", "sniper": "Sniper", "thrown": "Thrown"}

const WEAPONS := {
	"fists": {"name": "Fists", "order": 0, "kind": "melee", "class": "hand", "color": Color(0.36, 0.40, 0.46)},
	"nightstick": {
		"name": "Nightstick", "order": 1, "kind": "melee", "class": "melee", "color": Color(0.16, 0.36, 0.78),
		"damage": 18.0, "reach": 1.6, "rate": 0.55, "pickup": 1, "max": 1,
	},
	"pistol": {
		"name": "Pistol", "order": 2, "class": "handgun", "color": Color(0.22, 0.56, 0.28), "kind": "gun", "clip": 17, "damage": 25.0, "rate": 0.3,
		"auto": false, "pellets": 1, "spread": 0.55, "range": 70.0, "reload": 1.3, "recoil": 4.0,
		"pickup": 68, "loud": 1.0, "push": 3.0, "walk": 2.4, "max": 255,
	},
	"boca_bedj_pistol": {
		"name": "Boca Bedj Pistol", "order": 3, "class": "handgun", "color": Color(0.6, 0.27, 0.13), "kind": "gun", "clip": 1,
		"damage": 70.0, "rate": 0.4, "auto": false, "pellets": 1, "spread": 2.2, "range": 40.0, "near": 4.0,
		"far": 14.0, "reload": 3.4, "recoil": 10.0, "pickup": 12, "loud": 1.4, "push": 6.0, "walk": 2.4,
		"max": 40, "smoke": true, "casings": false,
	},
	"boca_bedj_shotgun": {
		"name": "Boca Bedj Shotgun", "order": 4, "class": "shotgun", "color": Color(0.7, 0.45, 0.16), "kind": "gun", "clip": 1,
		"damage": 18.0, "rate": 0.5, "auto": false, "pellets": 9, "spread": 7.0, "range": 30.0, "near": 3.0,
		"far": 12.0, "reload": 4.2, "recoil": 16.0, "pickup": 10, "loud": 1.8, "push": 5.0, "walk": 2.2,
		"max": 30, "smoke": true, "casings": false,
	},
	"smg": {
		"name": "SMG", "order": 5, "class": "smg", "color": Color(0.72, 0.22, 0.52), "kind": "gun", "clip": 50, "damage": 12.0, "rate": 0.075,
		"auto": true, "pellets": 1, "spread": 1.4, "range": 55.0, "reload": 1.5, "recoil": 1.6,
		"pickup": 150, "loud": 0.85, "push": 1.5, "walk": 2.4, "max": 500,
	},
	"assault_rifle": {
		"name": "Assault Rifle", "order": 6, "class": "rifle", "color": Color(0.82, 0.42, 0.12), "kind": "gun", "clip": 30, "damage": 22.0,
		"rate": 0.105, "auto": true, "pellets": 1, "spread": 0.9, "range": 95.0, "reload": 1.9,
		"recoil": 3.0, "pickup": 120, "loud": 1.3, "push": 3.0, "walk": 2.2, "max": 360,
	},
	"lmg": {
		"name": "LMG", "order": 7, "class": "heavy", "color": Color(0.45, 0.27, 0.72), "kind": "gun", "clip": 100, "damage": 20.0, "rate": 0.085,
		"auto": true, "pellets": 1, "spread": 1.8, "range": 85.0, "reload": 3.2, "recoil": 2.6,
		"pickup": 200, "loud": 1.5, "push": 3.5, "walk": 1.7, "max": 600,
	},
	"sniper": {
		"name": "Sniper Rifle", "order": 8, "class": "sniper", "color": Color(0.52, 0.34, 0.17), "kind": "gun", "clip": 5, "damage": 110.0,
		"rate": 1.25, "auto": false, "pellets": 1, "spread": 0.08, "range": 220.0, "reload": 2.4,
		"recoil": 12.0, "pickup": 20, "loud": 2.0, "push": 9.0, "walk": 2.0, "max": 50,
	},
	"grenade": {
		"name": "Grenade", "order": 9, "class": "thrown", "color": Color(0.30, 0.45, 0.20), "kind": "thrown", "pickup": 5, "fuse": 3.0,
		"radius": 7.0, "damage": 150.0, "throw": [9.0, 21.0], "mass": 0.4, "max": 10, "loft": 0.62,
	},
	"molotov": {
		"name": "Molotov", "order": 10, "class": "thrown", "color": Color(0.86, 0.30, 0.14), "kind": "thrown", "pickup": 5, "radius": 3.2,
		"damage": 6.0, "burn": 9.0, "throw": [8.0, 19.0], "mass": 0.6, "max": 10, "loft": 0.38,
	},
	"bottle": {
		"name": "Bottle", "order": 11, "class": "thrown", "color": Color(0.12, 0.58, 0.54), "kind": "thrown", "pickup": 8, "damage": 12.0,
		"throw": [9.0, 21.0], "mass": 0.45, "max": 10, "loft": 0.2,
	},
	"rock": {
		"name": "Calçada Stone", "order": 12, "class": "thrown", "color": Color(0.55, 0.52, 0.47), "kind": "thrown", "pickup": 10, "damage": 18.0,
		"throw": [10.0, 22.0], "mass": 0.6, "max": 12, "loft": 0.16,
	},
}


static func get_spec(id: String) -> Dictionary:
	return WEAPONS.get(id, WEAPONS.fists)


static func is_gun(id: String) -> bool:
	return WEAPONS.has(id) and String(WEAPONS[id].kind) == "gun"


static func is_thrown(id: String) -> bool:
	return WEAPONS.has(id) and String(WEAPONS[id].kind) == "thrown"


## Anything held in the hand that isn't fists (a gun or something to throw).
static func is_held(id: String) -> bool:
	return is_gun(id) or is_thrown(id)


static func title(id: String) -> String:
	return String(get_spec(id).get("name", id.capitalize()))


## Weapon ids in wheel order.
static func ordered() -> Array:
	var ids := WEAPONS.keys()
	ids.sort_custom(func(a: String, b: String) -> bool:
		return int(WEAPONS[a].order) < int(WEAPONS[b].order))
	return ids


static func is_melee_weapon(id: String) -> bool:
	return WEAPONS.has(id) and String(WEAPONS[id].kind) == "melee" and id != "fists"


## How much of a gun's damage a hit at `dist` metres does (falloff, see near/far).
static func falloff(id: String, dist: float) -> float:
	var s := get_spec(id)
	if not s.has("far"):
		return 1.0
	var near := float(s.near)
	var far := float(s.far)
	return lerpf(1.0, FAR_DAMAGE, clampf((dist - near) / maxf(0.1, far - near), 0.0, 1.0))


static func class_of(id: String) -> String:
	return String(get_spec(id).get("class", "hand"))


static func color_of(id: String) -> Color:
	return get_spec(id).get("color", Color(0.36, 0.40, 0.46))


## The HUD / wheel icon: a white shape with a black outline (drawn over the weapon's colour).
static func icon_path(id: String) -> String:
	for ext in ["png", "svg"]:
		var p := "res://assets/ui/icons/%s.%s" % [id, ext]
		if ResourceLoader.exists(p):
			return p
	return ""
