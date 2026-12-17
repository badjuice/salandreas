class_name VehicleSpawns
extends RefCounted
## Where the vehicles are parked: random but fixed (seeded), worked out at bake time and
## stored as markers in the world scene (VehicleSpawns/*, meta model and color).
##   cars: two of each, at the kerb on the right-hand side of town streets, lined up with
##     the road, away from junctions, buildings and walls, at least 30 m apart; the first
##     one (an aluguer) close to where the player starts (GTA always leaves a car nearby)
##   cars: eight of each model in town
##   the Ferrarghini supercar: two, at the kerb in town
##   quad and bike: four each on dirt off the edge of town, beach tracks and the hills
##   the barren lands (far from any road or house): off-roaders, pickups and wagons left out
##     in the desert, so walking out there is never a dead end
## The museum's scale model marks the same spots.

const SEED := 20261207
const CAR_GAP := 30.0
const CARS := ["nakato_aluguer", "nakato_hilo", "duna_cruiser", "nakato_dynamo"]
const OFFROAD := ["brutus_monstro", "ventania_450"]
const CARS_EACH := 8
const BARREN := ["brutus_monstro", "ventania_450", "duna_cruiser", "nakato_hilo", "brutus_monstro", "ventania_450", "duna_cruiser", "nakato_hilo"]
const BARREN_GAP := 90.0
const OFFROAD_EACH := 4
const SUPER_EACH := 2


## [{id, pos: Vector3, yaw, color: Color}]
static func compute(map: MapData, player_spawn := Vector3.INF) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var out := []
	var kerb := _kerb_candidates(map, rng)
	# the first car near the player's start
	if player_spawn != Vector3.INF and not kerb.is_empty():
		var best := -1
		var best_d := INF
		for i in kerb.size():
			var d: float = (kerb[i].pos as Vector3).distance_to(player_spawn)
			if d > 9.0 and d < best_d:
				best_d = d
				best = i
		if best >= 0:
			out.append(_spot(CARS[0], kerb[best], 0))
			kerb.remove_at(best)
	var plan := []
	for id: String in CARS:
		for k in CARS_EACH:
			plan.append(id)
	if not out.is_empty():
		plan.erase(CARS[0])
	for id: String in plan:
		var tries := 0
		while tries < 400 and not kerb.is_empty():
			tries += 1
			var i := rng.randi_range(0, kerb.size() - 1)
			var c: Dictionary = kerb[i]
			if _far_enough(out, c.pos, CAR_GAP):
				out.append(_spot(id, c, out.size()))
				kerb.remove_at(i)
				break
	var dirt := _dirt_candidates(map, rng)
	for id: String in OFFROAD:
		for k in OFFROAD_EACH:
			var tries := 0
			while tries < 400 and not dirt.is_empty():
				tries += 1
				var i := rng.randi_range(0, dirt.size() - 1)
				var c: Dictionary = dirt[i]
				if _far_enough(out, c.pos, CAR_GAP * 1.5):
					out.append(_spot(id, c, out.size()))
					dirt.remove_at(i)
					break
	# a few cars in the stadium car park, nose in
	var lot := StadiumBuilder.parking_lot(map)
	if not lot.is_empty():
		var stalls: Array = lot.stalls.duplicate()
		var placed := 0
		for k in 40:
			if placed >= 4 or stalls.is_empty():
				break
			var i := rng.randi_range(0, stalls.size() - 1)
			var st: Array = stalls[i]
			stalls.remove_at(i)
			var c: Vector2 = st[0]
			var f: Vector2 = st[1]
			var pos := Vector3(c.x, map.height_at(c.x, c.y), c.y)
			if not _far_enough(out, pos, 5.5):
				continue
			out.append(_spot(CARS[(placed + 1) % CARS.size()], {"pos": pos, "yaw": atan2(-f.x, -f.y)}, out.size()))
			placed += 1
	# the gym: a quad and a pickup by the vehicle ramps
	var rs := GymBuilder.ramp_spot(map)
	if rs != Vector3.INF:
		out.append(_spot("brutus_monstro", {"pos": rs + Vector3(-30.0, 0, -2.6), "yaw": -PI / 2.0}, out.size()))
		out.append(_spot("nakato_hilo", {"pos": rs + Vector3(-30.0, 0, 2.6), "yaw": -PI / 2.0}, out.size()))
	var barren := _barren_candidates(map, rng)
	for id: String in BARREN:
		var tries := 0
		while tries < 400 and not barren.is_empty():
			tries += 1
			var i := rng.randi_range(0, barren.size() - 1)
			var c: Dictionary = barren[i]
			if _far_enough(out, c.pos, BARREN_GAP):
				var spot := _spot(id, c, out.size())
				spot["barren"] = true
				out.append(spot)
				barren.remove_at(i)
				break
	# the supercar: a couple parked in town, picked last so every other spot stays where it was
	for k in SUPER_EACH:
		var tries := 0
		while tries < 400 and not kerb.is_empty():
			tries += 1
			var i := rng.randi_range(0, kerb.size() - 1)
			var c: Dictionary = kerb[i]
			if _far_enough(out, c.pos, CAR_GAP):
				out.append(_spot("ferrarghini", c, out.size()))
				kerb.remove_at(i)
				break
	return out


## Open desert well away from roads and houses: flat enough to park on.
static func _barren_candidates(map: MapData, rng: RandomNumberGenerator) -> Array:
	var out := []
	for k in 8000:
		var c := map.origin + Vector2(rng.randf() * map.size.x, rng.randf() * map.size.y)
		if not map.contains(c, 40.0) or map.on_dev_island(c, 0.3) or map.near_bridge(c, 20.0) or map.in_port(c, 30.0):
			continue
		var y := map.height_at(c.x, c.y)
		if y < map.sea_level + 2.0 or not _flat(map, c, 0.96):
			continue
		if map.road_clearance(c) < 45.0 or map.inside_building(c, 30.0) or not map.area_at(c).is_empty():
			continue
		var bad := false
		for t in map.trees:
			var tp: Vector3 = t.pos
			if Vector2(tp.x, tp.z).distance_to(c) < 4.0:
				bad = true
				break
		if bad:
			continue
		out.append({"pos": Vector3(c.x, y, c.y), "yaw": rng.randf() * TAU})
	return out


## Flat enough over the whole footprint (not just at its middle): the normal at the centre
## and 2.5 m round it, and the ground no more than 0.5 m higher on one side.
static func _flat(map: MapData, c: Vector2, min_up: float) -> bool:
	var lo := INF
	var hi := -INF
	for o: Vector2 in [Vector2.ZERO, Vector2(2.5, 0), Vector2(-2.5, 0), Vector2(0, 2.5), Vector2(0, -2.5)]:
		if map.normal_at(c.x + o.x, c.y + o.y).y < min_up:
			return false
		var h := map.height_at(c.x + o.x, c.y + o.y)
		lo = minf(lo, h)
		hi = maxf(hi, h)
	return hi - lo < 0.5


static func _spot(id: String, c: Dictionary, n: int) -> Dictionary:
	var colors: Array = VehicleCatalog.spec(id).colors
	return {"id": id, "pos": c.pos, "yaw": c.yaw, "color": colors[(n * 7 + 3) % colors.size()]}


static func _far_enough(out: Array, p: Vector3, gap: float) -> bool:
	for o in out:
		if (o.pos as Vector3).distance_to(p) < gap:
			return false
	return true


## Points at the right-hand kerb of town streets, every 7 m.
static func _kerb_candidates(map: MapData, rng: RandomNumberGenerator) -> Array:
	var out := []
	for road in map.roads:
		if road["class"] not in ["minor", "major", "unknown"] or float(road.width) < 5.0:
			continue
		var pts: PackedVector3Array = road.points
		for i in pts.size() - 1:
			var a := Vector2(pts[i].x, pts[i].z)
			var b := Vector2(pts[i + 1].x, pts[i + 1].z)
			var seg := a.distance_to(b)
			if seg < 9.0:
				continue
			var d := (b - a) / seg
			var right := Vector2(-d.y, d.x)
			var off: float = float(road.width) * 0.5 - 1.15
			var t := 4.5 + rng.randf() * 3.0
			while t < seg - 4.5:
				var c := a + d * t + right * off
				t += 7.0
				if _car_fits(map, c, d, int(road.id)):
					var y := map.height_at(c.x, c.y)
					out.append({"pos": Vector3(c.x, y, c.y), "yaw": atan2(-d.x, -d.y)})
	return out


static func _car_fits(map: MapData, c: Vector2, d: Vector2, road_id: int) -> bool:
	if not map.contains(c, 30.0) or map.on_dev_island(c, 0.25) or map.near_bridge(c, 6.0) or map.in_port(c, 6.0):
		return false
	if map.height_at(c.x, c.y) < map.sea_level + 1.5 or map.normal_at(c.x, c.y).y < 0.97:
		return false
	if not map.area_at(c).is_empty():
		return false
	# no junction: other roads well clear of the car
	if map.road_clearance(c, false, road_id) < 1.5:
		return false
	var side := Vector2(-d.y, d.x)
	for k in [-2.8, 0.0, 2.8]:
		for s in [-1.1, 1.1]:
			var q: Vector2 = c + d * float(k) + side * float(s)
			if map.inside_building(q, 0.8):
				return false
	for w in map.alley_walls:
		if Geometry2D.get_closest_point_to_segment(c, w.a, w.b).distance_to(c) < 3.5:
			return false
	for p in map.points:
		if (p.pos as Vector2).distance_to(c) < 6.0:
			return false
	for t in map.trees:
		var tp: Vector3 = t.pos
		if Vector2(tp.x, tp.z).distance_to(c) < 3.2:
			return false
	return true


## Open ground near (but off) the roads: town edge, beach tracks, the hills.
static func _dirt_candidates(map: MapData, rng: RandomNumberGenerator) -> Array:
	var out := []
	for k in 6000:
		var c := map.origin + Vector2(rng.randf() * map.size.x, rng.randf() * map.size.y)
		if not map.contains(c, 40.0) or map.on_dev_island(c, 0.3) or map.near_bridge(c, 10.0) or map.in_port(c, 15.0):
			continue
		var y := map.height_at(c.x, c.y)
		if y < map.sea_level + 1.5 or not _flat(map, c, 0.96):
			continue
		var rc := map.road_clearance(c)
		if rc < 4.0 or rc > 35.0 or map.inside_building(c, 4.0) or not map.area_at(c).is_empty():
			continue
		var bad := false
		for w in map.alley_walls:
			if Geometry2D.get_closest_point_to_segment(c, w.a, w.b).distance_to(c) < 4.0:
				bad = true
				break
		for t in map.trees:
			var tp: Vector3 = t.pos
			if not bad and Vector2(tp.x, tp.z).distance_to(c) < 3.5:
				bad = true
		if bad:
			continue
		out.append({"pos": Vector3(c.x, y, c.y), "yaw": rng.randf() * TAU})
	return out
