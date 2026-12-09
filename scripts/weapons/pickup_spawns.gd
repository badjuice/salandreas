class_name PickupSpawns
extends RefCounted
## Where the world pickups are: random but fixed (seeded), worked out at bake time and stored
## as markers in the world scene (PickupSpawns/*, meta "kind").
##   near the start: a pistol, a heart, body armour, a bottle and a stone a short walk away (GTA always leaves
##     the first weapon close by)
##   town: guns (homemade Boca Bedj among them), things to throw, hearts and armour on the
##     sidewalks, at least 55 m apart
##   the barren lands: a few out in the desert, as a reason to walk out there

const SEED := 20261208
const GAP := 55.0
const START := ["pistol", "health", "armor", "bottle", "rock"]
## scattered all over town: lots of the small stuff, fewer big guns
const TOWN := [
	"pistol", "smg", "health", "rock", "armor", "boca_bedj_pistol", "bottle", "assault_rifle", "molotov",
	"boca_bedj_shotgun", "grenade", "health", "rock", "smg", "lmg", "bottle", "armor", "sniper", "pistol",
	"molotov", "boca_bedj_pistol", "health", "rock", "assault_rifle", "grenade", "smg", "bottle", "armor",
	"boca_bedj_shotgun", "pistol", "health", "rock", "molotov", "lmg", "sniper", "bottle", "grenade", "smg",
	"boca_bedj_pistol", "health", "rock", "assault_rifle", "armor", "boca_bedj_shotgun",
]
const BARREN := ["sniper", "armor", "assault_rifle", "health", "boca_bedj_shotgun", "grenade", "lmg", "molotov", "smg", "boca_bedj_pistol"]


## [{kind, pos: Vector3}]
static func compute(map: MapData, player_spawn := Vector3.INF) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var cars: Array = map.get_meta("vehicle_spawns", [])
	var walk := _sidewalk_candidates(map, rng, cars)
	var out := []
	if player_spawn != Vector3.INF:
		walk.sort_custom(func(a: Vector3, b: Vector3) -> bool:
			return a.distance_squared_to(player_spawn) < b.distance_squared_to(player_spawn))
		var k := 0
		for p: Vector3 in walk:
			if k >= START.size():
				break
			var d := p.distance_to(player_spawn)
			if d > 7.0 and _far_enough(out, p, 9.0):
				out.append({"kind": START[k], "pos": p})
				k += 1
	for kind: String in TOWN:
		var tries := 0
		while tries < 600 and not walk.is_empty():
			tries += 1
			var i := rng.randi_range(0, walk.size() - 1)
			var p: Vector3 = walk[i]
			if _far_enough(out, p, GAP):
				out.append({"kind": kind, "pos": p})
				walk.remove_at(i)
				break
	var barren := VehicleSpawns._barren_candidates(map, rng)
	for kind: String in BARREN:
		var tries := 0
		while tries < 400 and not barren.is_empty():
			tries += 1
			var i := rng.randi_range(0, barren.size() - 1)
			var p: Vector3 = barren[i].pos
			if _far_enough(out, p, GAP * 2.5) and _far_enough(cars, p, 8.0):
				out.append({"kind": kind, "pos": p})
				barren.remove_at(i)
				break
	return out


## The middle of the sidewalks of town streets, every 11 m, clear of houses, trees and cars.
static func _sidewalk_candidates(map: MapData, rng: RandomNumberGenerator, cars: Array) -> Array:
	var out := []
	for road in map.roads:
		if not bool(road.sidewalk) or float(road.sidewalk_width) < 1.2:
			continue
		var pts: PackedVector3Array = road.points
		for i in pts.size() - 1:
			var a := Vector2(pts[i].x, pts[i].z)
			var b := Vector2(pts[i + 1].x, pts[i + 1].z)
			var seg := a.distance_to(b)
			if seg < 6.0:
				continue
			var d := (b - a) / seg
			var side := 1.0 if rng.randf() < 0.5 else -1.0
			var n := Vector2(-d.y, d.x) * side
			var off: float = float(road.width) * 0.5 + float(road.sidewalk_width) * 0.5
			var t := 3.0 + rng.randf() * 5.0
			while t < seg - 3.0:
				var c := a + d * t + n * off
				t += 11.0
				if _fits(map, c, int(road.id), cars):
					out.append(Vector3(c.x, map.height_at(c.x, c.y), c.y))
	return out


static func _fits(map: MapData, c: Vector2, road_id: int, cars: Array) -> bool:
	if not map.contains(c, 30.0) or map.on_dev_island(c, 0.25) or map.near_bridge(c, 6.0) or map.in_port(c, 4.0):
		return false
	if map.height_at(c.x, c.y) < map.sea_level + 1.0:
		return false
	if map.inside_building(c, 1.0) or map.road_clearance(c, false, road_id) < 0.8:
		return false
	for t in map.trees:
		var tp: Vector3 = t.pos
		if Vector2(tp.x, tp.z).distance_to(c) < 1.6:
			return false
	for p in map.points:
		if (p.pos as Vector2).distance_to(c) < 3.0:
			return false
	for v in cars:
		var vp: Vector3 = v.pos
		if Vector2(vp.x, vp.z).distance_to(c) < 5.0:
			return false
	return true


static func _far_enough(out: Array, p: Vector3, gap: float) -> bool:
	for o in out:
		if (o.pos as Vector3).distance_to(p) < gap:
			return false
	return true
