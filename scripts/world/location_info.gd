class_name LocationInfo
extends Node
## Street and neighbourhood names for any point of the map, baked from tools/districts.py
## (neighbourhoods of about the same size, bordered by roads, with real Sal names) and the
## road names (real OSM names plus fictional ones). The HUD asks it where the player is
## (GTA-style location text).

## Local names win within a radius: hill tops (Morro Curral), the harbour, islets, the bridge.
const LOCAL_RADIUS := {"peak": 160.0, "volcano": 160.0, "harbour": 90.0, "islet": 110.0, "bridge": 120.0}

@export var default_zone := "Espargos"
## Off the core (the rest of the island): the nearest OSM place within its reach, else this
const BADLANDS := "Badlands"
const FAR_REACH := {"town": 2500.0, "village": 1200.0, "suburb": 900.0, "hamlet": 700.0,
	"neighbourhood": 600.0, "locality": 600.0}
@export var far_names: PackedStringArray
@export var far_pos: PackedVector2Array
@export var far_radius: PackedFloat32Array
@export var place_names: PackedStringArray
@export var place_pos: PackedVector2Array
@export var place_radius: PackedFloat32Array
@export var district_names: PackedStringArray
@export var district_mask: PackedByteArray
@export var mask_cols := 0
@export var mask_rows := 0
@export var mask_origin := Vector2.ZERO
@export var mask_step := 2.0
@export var spot_names: PackedStringArray
@export var spot_pos: PackedVector2Array
@export var spot_radius: PackedFloat32Array
@export var street_names: PackedStringArray
@export var seg_a: PackedVector2Array
@export var seg_b: PackedVector2Array
@export var seg_street: PackedInt32Array
@export var seg_reach: PackedFloat32Array
## 1 where the ground is paved (roads, sidewalks, plazas, the port): vehicles grip better
## there than on sand and rock. Same grid as the district mask.
@export var paved_mask: PackedByteArray


static func build(map: MapData) -> LocationInfo:
	var info := LocationInfo.new()
	info.name = "LocationInfo"
	# the fallback zone: the town nearest the middle of the map (Espargos, not Palmeira)
	var mid := map.origin + map.size * 0.5
	var best_town := INF
	for pl in map.places:
		if pl.type == "town":
			if pl.pos.distance_to(mid) < best_town:
				best_town = pl.pos.distance_to(mid)
				info.default_zone = pl.name
			continue
		if not LOCAL_RADIUS.has(pl.type):
			continue      # suburbs: the neighbourhood mask covers them
		info.place_names.append(pl.name)
		info.place_pos.append(pl.pos)
		info.place_radius.append(LOCAL_RADIUS[pl.type])
	for pl in map.island_places:
		info.far_names.append(pl.name)
		info.far_pos.append(pl.pos)
		info.far_radius.append(FAR_REACH.get(pl.type, 600.0))
	for d in map.districts:
		info.district_names.append(d.name)
	info.district_mask = map.district_mask
	info.mask_cols = map.cols
	info.mask_rows = map.rows
	info.mask_origin = map.origin
	info.mask_step = map.step
	for sp in map.spots:
		info.spot_names.append(sp.name)
		info.spot_pos.append(sp.pos)
		info.spot_radius.append(sp.radius)
	var ids := {}
	for road in map.roads:
		if road.name == "":
			continue
		if not ids.has(road.name):
			ids[road.name] = info.street_names.size()
			info.street_names.append(road.name)
		var pts: PackedVector3Array = road.points
		for i in pts.size() - 1:
			info.seg_a.append(Vector2(pts[i].x, pts[i].z))
			info.seg_b.append(Vector2(pts[i + 1].x, pts[i + 1].z))
			info.seg_street.append(ids[road.name])
			info.seg_reach.append(road.width * 0.5 + road.sidewalk_width + 2.0)
	info.paved_mask = _paved(map)
	return info


static func _paved(map: MapData) -> PackedByteArray:
	var mask := PackedByteArray()
	mask.resize(map.cols * map.rows)
	var mark := func(p: Vector2) -> void:
		var c := int(round((p.x - map.origin.x) / map.step))
		var r := int(round((p.y - map.origin.y) / map.step))
		if c >= 0 and r >= 0 and c < map.cols and r < map.rows:
			mask[r * map.cols + c] = 1
	for road in map.roads:
		if road["class"] == "path":
			continue
		var half: float = road.width * 0.5 + (road.sidewalk_width if road.sidewalk else 0.0) + 0.5
		var pts: PackedVector3Array = road.points
		for i in pts.size() - 1:
			var a := Vector2(pts[i].x, pts[i].z)
			var b := Vector2(pts[i + 1].x, pts[i + 1].z)
			var lo := Vector2(minf(a.x, b.x), minf(a.y, b.y)) - Vector2.ONE * half
			var hi := Vector2(maxf(a.x, b.x), maxf(a.y, b.y)) + Vector2.ONE * half
			var x := snappedf(lo.x, map.step)
			while x <= hi.x:
				var z := snappedf(lo.y, map.step)
				while z <= hi.y:
					var q := Vector2(x, z)
					if Geometry2D.get_closest_point_to_segment(q, a, b).distance_to(q) <= half:
						mark.call(q)
					z += map.step
				x += map.step
	var paved_polys: Array = []
	for ar in map.areas:
		if ar.kind in ["plaza", "stadium", "pitch"]:
			paved_polys.append(ar.polygon)
	paved_polys.append_array(map.airport.get("paved", []))    # runway, taxiways, apron
	for poly: PackedVector2Array in paved_polys:
		var lo := Vector2(INF, INF)
		var hi := -lo
		for p in poly:
			lo = lo.min(p)
			hi = hi.max(p)
		var x := snappedf(lo.x, map.step)
		while x <= hi.x:
			var z := snappedf(lo.y, map.step)
			while z <= hi.y:
				if Geometry2D.is_point_in_polygon(Vector2(x, z), poly):
					mark.call(Vector2(x, z))
				z += map.step
			x += map.step
	return mask


## True on roads, sidewalks, plazas, the airport's pavement (vehicle grip).
func paved(p: Vector2) -> bool:
	if paved_mask.is_empty():
		return true
	var c := int(round((p.x - mask_origin.x) / mask_step))
	var r := int(round((p.y - mask_origin.y) / mask_step))
	if c < 0 or r < 0 or c >= mask_cols or r >= mask_rows:
		return false
	return paved_mask[r * mask_cols + c] == 1


## Neighbourhood name (local names such as the summit or an islet win close to them).
func zone_at(p: Vector2) -> String:
	for i in place_names.size():
		if p.distance_to(place_pos[i]) < place_radius[i]:
			return place_names[i]
	var d := district_index(p)
	if d < 0:
		# in the sea just off the coast: the nearest neighbourhood within 60 m
		for r in [10.0, 25.0, 40.0, 60.0]:
			for k in 8:
				d = district_index(p + Vector2.from_angle(k * TAU / 8.0) * r)
				if d >= 0:
					return district_names[d]
		var off_core := p.x < mask_origin.x or p.y < mask_origin.y \
			or p.x > mask_origin.x + (mask_cols - 1) * mask_step or p.y > mask_origin.y + (mask_rows - 1) * mask_step
		if not off_core or far_names.is_empty():
			return default_zone
		var best := BADLANDS
		var best_k := INF
		for i in far_names.size():
			var k := p.distance_to(far_pos[i]) / far_radius[i]
			if k < 1.0 and k < best_k:
				best_k = k
				best = far_names[i]
		return best
	return district_names[d]


func district_index(p: Vector2) -> int:
	if district_mask.is_empty():
		return -1
	var c := int(round((p.x - mask_origin.x) / mask_step))
	var r := int(round((p.y - mask_origin.y) / mask_step))
	if c < 0 or r < 0 or c >= mask_cols or r >= mask_rows:
		return -1
	var v := district_mask[r * mask_cols + c]
	return v - 1 if v > 0 and v <= district_names.size() else -1


## Name of the street (or plaza / pitch) at p, or "" when not on a named one.
func street_at(p: Vector2) -> String:
	for i in spot_names.size():
		if p.distance_to(spot_pos[i]) < spot_radius[i] * 0.7:
			return spot_names[i]
	var best := ""
	var best_d := INF
	for i in seg_a.size():
		var q := Geometry2D.get_closest_point_to_segment(p, seg_a[i], seg_b[i])
		var d := p.distance_to(q)
		if d <= seg_reach[i] and d < best_d:
			best_d = d
			best = street_names[seg_street[i]]
	return best
