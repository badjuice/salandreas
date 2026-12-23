class_name IslandRoadBuilder
extends RefCounted
## The roads of the rest of the island (island_roads.json: OpenStreetMap roads off the core, see
## tools/island_base.py): plain ribbons draped on the ground, asphalt or dirt, in tiles that show
## within RANGE of the camera. No sidewalks, paint or kerbs out there: the EN1 to Santa Maria,
## the Murdeira and Pedra de Lume roads and the desert tracks.

const TILE := 512.0
const RANGE := 900.0
const LIFT := 0.12          # above the ground (the 8 m ground is fitted to 0.3 m between samples)
const SAMPLE := 3.0         # ribbon cross-sections at most this far apart


static func build(map: MapData, mats: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "IslandRoads"
	var path := "res://data/espargos/island_roads.json"
	if not FileAccess.file_exists(path):
		return root
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Array:
		return root
	var tiles := {}
	var n := 0
	for r: Dictionary in data:
		var mat: Material = mats.road if bool(r.paved) else mats.get("track", mats.road)
		var w: float = float(r.width)
		var pts := PackedVector2Array()
		for p in r.points:
			pts.append(Vector2(p[0], p[2]))
		# denser where the ground bends: a cross-section every SAMPLE metres
		var line := PackedVector2Array()
		for i in pts.size() - 1:
			var k := maxi(1, ceili(pts[i].distance_to(pts[i + 1]) / SAMPLE))
			for j in k:
				line.append(pts[i].lerp(pts[i + 1], float(j) / k))
		line.append(pts[pts.size() - 1])
		for i in line.size() - 1:
			var a := line[i]
			var b := line[i + 1]
			var key := Vector2i(floori((a.x + b.x) * 0.5 / TILE), floori((a.y + b.y) * 0.5 / TILE))
			if not tiles.has(key):
				var mb := MeshBuilder.new()
				mb.planar_uv = {mats.road: true}
				tiles[key] = mb
			var da := _dir(line, i)
			var db := _dir(line, i + 1)
			var sa := Vector2(-da.y, da.x) * w * 0.5
			var sb := Vector2(-db.y, db.x) * w * 0.5
			var mb: MeshBuilder = tiles[key]
			mb.add_quad(mat, _v(map, a - sa), _v(map, a + sa), _v(map, b + sb), _v(map, b - sb), Vector3.UP,
				Vector2(0, 0), Vector2(1, 0), Vector2(1, a.distance_to(b) / w), Vector2(0, a.distance_to(b) / w))
		n += 1
	for key: Vector2i in tiles:
		var mi := MeshInstance3D.new()
		mi.name = "Tile_%d_%d" % [key.x, key.y]
		mi.mesh = (tiles[key] as MeshBuilder).commit()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = RANGE
		mi.visibility_range_end_margin = 40.0
		root.add_child(mi)
	print("[island roads] %d roads in %d tiles" % [n, tiles.size()])
	return root


static func _dir(line: PackedVector2Array, i: int) -> Vector2:
	var a := line[maxi(i - 1, 0)]
	var b := line[mini(i + 1, line.size() - 1)]
	var d := b - a
	return d.normalized() if d.length_squared() > 1e-8 else Vector2.RIGHT


static func _v(map: MapData, p: Vector2) -> Vector3:
	return Vector3(p.x, map.height_at(p.x, p.y) + LIFT, p.y)
