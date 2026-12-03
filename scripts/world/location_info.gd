class_name LocationInfo
extends Node
## Street and district names for any point of the map, baked from OpenStreetMap data.
## The HUD asks it where the player is (GTA-style location text).

const PEAK_RADIUS := 160.0      # a hill name (Monte Curral) only counts near its top

@export var default_zone := "Espargos"
@export var place_names: PackedStringArray
@export var place_pos: PackedVector2Array
@export var place_is_peak: PackedByteArray
@export var street_names: PackedStringArray
@export var seg_a: PackedVector2Array
@export var seg_b: PackedVector2Array
@export var seg_street: PackedInt32Array
@export var seg_reach: PackedFloat32Array


static func build(map: MapData) -> LocationInfo:
	var info := LocationInfo.new()
	info.name = "LocationInfo"
	for pl in map.places:
		if pl.type == "town":
			info.default_zone = pl.name
			continue
		info.place_names.append(pl.name)
		info.place_pos.append(pl.pos)
		info.place_is_peak.append(1 if pl.type in ["peak", "volcano"] else 0)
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
	return info


## District name: the nearest named place (hill tops win close to the top).
func zone_at(p: Vector2) -> String:
	var best := default_zone
	var best_d := INF
	for i in place_names.size():
		var d := p.distance_to(place_pos[i])
		if place_is_peak[i]:
			if d < PEAK_RADIUS:
				return place_names[i]
			continue
		if d < best_d:
			best_d = d
			best = place_names[i]
	return best


## Name of the street at p, or "" when not on a named street.
func street_at(p: Vector2) -> String:
	var best := ""
	var best_d := INF
	for i in seg_a.size():
		var q := Geometry2D.get_closest_point_to_segment(p, seg_a[i], seg_b[i])
		var d := p.distance_to(q)
		if d <= seg_reach[i] and d < best_d:
			best_d = d
			best = street_names[seg_street[i]]
	return best
