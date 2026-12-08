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

const WEAPONS := {
	"fists": {"name": "Fists", "order": 0, "kind": "melee"},
	"pistol": {
		"name": "Pistol", "order": 1, "kind": "gun", "clip": 17, "damage": 25.0, "rate": 0.3,
		"auto": false, "pellets": 1, "spread": 0.55, "range": 70.0, "reload": 1.3, "recoil": 4.0,
		"pickup": 68, "loud": 1.0, "push": 3.0, "walk": 2.4, "max": 255,
	},
	"smg": {
		"name": "SMG", "order": 2, "kind": "gun", "clip": 50, "damage": 12.0, "rate": 0.075,
		"auto": true, "pellets": 1, "spread": 1.4, "range": 55.0, "reload": 1.5, "recoil": 1.6,
		"pickup": 150, "loud": 0.85, "push": 1.5, "walk": 2.4, "max": 500,
	},
	"assault_rifle": {
		"name": "Assault Rifle", "order": 3, "kind": "gun", "clip": 30, "damage": 22.0,
		"rate": 0.105, "auto": true, "pellets": 1, "spread": 0.9, "range": 95.0, "reload": 1.9,
		"recoil": 3.0, "pickup": 120, "loud": 1.3, "push": 3.0, "walk": 2.2, "max": 360,
	},
	"lmg": {
		"name": "LMG", "order": 4, "kind": "gun", "clip": 100, "damage": 20.0, "rate": 0.085,
		"auto": true, "pellets": 1, "spread": 1.8, "range": 85.0, "reload": 3.2, "recoil": 2.6,
		"pickup": 200, "loud": 1.5, "push": 3.5, "walk": 1.7, "max": 600,
	},
	"sniper": {
		"name": "Sniper Rifle", "order": 5, "kind": "gun", "clip": 5, "damage": 110.0,
		"rate": 1.25, "auto": false, "pellets": 1, "spread": 0.08, "range": 220.0, "reload": 2.4,
		"recoil": 12.0, "pickup": 20, "loud": 2.0, "push": 9.0, "walk": 2.0, "max": 50,
	},
	"grenade": {
		"name": "Grenade", "order": 6, "kind": "thrown", "pickup": 5, "fuse": 3.0,
		"radius": 7.0, "damage": 150.0, "throw": [9.0, 21.0], "mass": 0.4, "max": 10,
	},
	"molotov": {
		"name": "Molotov", "order": 7, "kind": "thrown", "pickup": 5, "radius": 3.2,
		"damage": 6.0, "burn": 9.0, "throw": [8.0, 19.0], "mass": 0.6, "max": 10,
	},
	"bottle": {
		"name": "Bottle", "order": 8, "kind": "thrown", "pickup": 8, "damage": 12.0,
		"throw": [9.0, 21.0], "mass": 0.45, "max": 10,
	},
	"rock": {
		"name": "Calçada Stone", "order": 9, "kind": "thrown", "pickup": 10, "damage": 18.0,
		"throw": [10.0, 22.0], "mass": 0.6, "max": 12,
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
