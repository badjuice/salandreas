class_name MapData
extends RefCounted
## Loads the converted map (tools/convert_maps.py output) and answers spatial queries:
## terrain height, distance to roads, nearby buildings. Used by the world builders.

const CELL := 16.0  # spatial hash cell size (m)

var cols: int
var rows: int
var step: float
var origin: Vector2          # Godot XZ of heightmap sample (0, 0)
var size: Vector2
var heights: PackedFloat32Array

var buildings: Array = []    # {id, height, base, top_ground, footprint: PackedVector2Array, center, radius}
var roads: Array = []        # {id, class, width, sidewalk, sidewalk_width, points: PackedVector3Array}
var trees: Array = []        # {pos: Vector3, trunk, crown}
var green_areas: Array = []  # PackedVector2Array each
var green_mask_path: String
var areas: Array = []        # landmarks: {kind, name, polygon: PackedVector2Array, ...} (pitch/stadium/plaza/pool)
var points: Array = []       # landmarks: {kind, name, pos: Vector2} (obelisk/statue/fuel)
var places: Array = []       # district / hill names: {name, pos: Vector2, type}

var _road_hash := {}         # Vector2i -> Array[Vector3i(road, seg, 0)]
var _bld_hash := {}          # Vector2i -> Array[int]


func load_dir(dir: String) -> Error:
	var meta: Dictionary = _read_json(dir.path_join("meta.json"))
	if meta.is_empty():
		return ERR_FILE_NOT_FOUND
	cols = int(meta.cols)
	rows = int(meta.rows)
	step = float(meta.step)
	origin = Vector2(meta.origin[0], meta.origin[1])
	size = Vector2(meta.size[0], meta.size[1])
	heights = FileAccess.get_file_as_bytes(dir.path_join("heightmap.bin")).to_float32_array()
	if heights.size() != cols * rows:
		push_error("heightmap size mismatch: %d vs %d" % [heights.size(), cols * rows])
		return ERR_INVALID_DATA

	for b in _read_json(dir.path_join("buildings.json")):
		var fp := PackedVector2Array()
		for p in b.footprint:
			fp.append(Vector2(p[0], p[1]))
		var c := Vector2.ZERO
		for p in fp:
			c += p
		c /= fp.size()
		var r := 0.0
		for p in fp:
			r = maxf(r, p.distance_to(c))
		var bd := {
			"id": int(b.id), "height": float(b.height), "base": float(b.base),
			"top_ground": float(b.top_ground), "footprint": fp, "center": c, "radius": r,
			# from OpenStreetMap (optional): kind (police, hospital, church, shop...), name,
			# signs (names to put on the facade), front [x, z, nx, nz, length] = street facade,
			# feature (police / hospital / fire_station) and its sign title
			"kind": String(b.get("kind", "")), "name": String(b.get("name", "")),
			"signs": Array(b.get("signs", [])), "feature": String(b.get("feature", "")),
			"title": String(b.get("title", "")),
		}
		if b.has("front"):
			var f: Array = b.front
			bd.front = {"pos": Vector2(f[0], f[1]), "normal": Vector2(f[2], f[3]), "length": float(f[4])}
		buildings.append(bd)
	for r in _read_json(dir.path_join("roads.json")):
		var pts := PackedVector3Array()
		for p in r.points:
			pts.append(Vector3(p[0], p[1], p[2]))
		roads.append({
			"id": int(r.id), "class": String(r["class"]), "width": float(r.width),
			"sidewalk": bool(r.sidewalk), "sidewalk_width": float(r.sidewalk_width), "points": pts,
			"name": String(r.get("name", "")),
		})
	for t in _read_json(dir.path_join("trees.json")):
		trees.append({"pos": Vector3(t.pos[0], t.pos[1], t.pos[2]), "trunk": float(t.trunk), "crown": float(t.crown)})
	for g in _read_json(dir.path_join("green_areas.json")):
		var poly := PackedVector2Array()
		for p in g:
			poly.append(Vector2(p[0], p[1]))
		green_areas.append(poly)
	green_mask_path = dir.path_join("green_mask.png")
	if FileAccess.file_exists(dir.path_join("landmarks.json")):
		var lm: Dictionary = _read_json(dir.path_join("landmarks.json"))
		for a in lm.get("areas", []):
			var poly := PackedVector2Array()
			for p in a.polygon:
				poly.append(Vector2(p[0], p[1]))
			var ad: Dictionary = a.duplicate()
			ad.polygon = poly
			ad.name = String(a.get("name", ""))
			if a.has("center"):
				ad.center = Vector2(a.center[0], a.center[1])
				ad.size = Vector2(a.size[0], a.size[1])
				ad.angle = float(a.angle)
			areas.append(ad)
		for pt in lm.get("points", []):
			points.append({"kind": String(pt.kind), "name": String(pt.get("name", "")),
				"pos": Vector2(pt.pos[0], pt.pos[1])})
		for pl in lm.get("places", []):
			places.append({"name": String(pl.name), "type": String(pl.type), "pos": Vector2(pl.pos[0], pl.pos[1])})
	_build_hashes()
	return OK


# ------------------------------------------------------------------ terrain --

func h(c: int, r: int) -> float:
	return heights[clampi(r, 0, rows - 1) * cols + clampi(c, 0, cols - 1)]


## Terrain height at a world XZ point. Matches the terrain mesh triangulation exactly
## (each cell split along the (0,0)-(1,1) diagonal), so draped geometry never clips.
func height_at(x: float, z: float) -> float:
	var fx := clampf((x - origin.x) / step, 0.0, cols - 1.0001)
	var fz := clampf((z - origin.y) / step, 0.0, rows - 1.0001)
	var c := int(fx)
	var r := int(fz)
	fx -= c
	fz -= r
	var h00 := h(c, r)
	var h10 := h(c + 1, r)
	var h01 := h(c, r + 1)
	var h11 := h(c + 1, r + 1)
	if fx >= fz:
		return h00 + fx * (h10 - h00) + fz * (h11 - h10)
	return h00 + fz * (h01 - h00) + fx * (h11 - h01)


func normal_at(x: float, z: float) -> Vector3:
	var e := step
	var dx := height_at(x + e, z) - height_at(x - e, z)
	var dz := height_at(x, z + e) - height_at(x, z - e)
	return Vector3(-dx, 2.0 * e, -dz).normalized()


func contains(p: Vector2, margin := 0.0) -> bool:
	return p.x >= origin.x + margin and p.y >= origin.y + margin \
		and p.x <= origin.x + size.x - margin and p.y <= origin.y + size.y - margin


# -------------------------------------------------------------------- roads --

## Distance from p to the edge of the nearest road surface (negative = on the road).
## include_sidewalk: treat sidewalks as part of the road. exclude: road id to ignore.
func road_clearance(p: Vector2, include_sidewalk := true, exclude := -1) -> float:
	var best := INF
	var cell := _cell(p)
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			for e in _road_hash.get(cell + Vector2i(dx, dz), []):
				if e.x == exclude:
					continue
				var road: Dictionary = roads[e.x]
				var a: Vector3 = road.points[e.y]
				var b: Vector3 = road.points[e.y + 1]
				var q := Geometry2D.get_closest_point_to_segment(p, Vector2(a.x, a.z), Vector2(b.x, b.z))
				var half: float = road.width * 0.5
				if include_sidewalk:
					half += road.sidewalk_width
				best = minf(best, p.distance_to(q) - half)
	return best


# ---------------------------------------------------------------- buildings --

func buildings_near(p: Vector2, radius: float) -> Array:
	var out := []
	var n := int(ceil(radius / CELL))
	var cell := _cell(p)
	for dz in range(-n, n + 1):
		for dx in range(-n, n + 1):
			for i in _bld_hash.get(cell + Vector2i(dx, dz), []):
				if buildings[i].center.distance_to(p) <= radius + buildings[i].radius:
					out.append(i)
	return out


func inside_building(p: Vector2, margin := 0.0) -> bool:
	for i in buildings_near(p, margin + 1.0):
		var fp: PackedVector2Array = buildings[i].footprint
		if Geometry2D.is_point_in_polygon(p, fp):
			return true
		if margin > 0.0:
			for k in fp.size():
				var q := Geometry2D.get_closest_point_to_segment(p, fp[k], fp[(k + 1) % fp.size()])
				if q.distance_to(p) < margin:
					return true
	return false


## Landmark area (pitch, stadium, plaza, pool) containing p, or an empty dictionary.
func area_at(p: Vector2, kinds := []) -> Dictionary:
	for a in areas:
		if (kinds.is_empty() or a.kind in kinds) and Geometry2D.is_point_in_polygon(p, a.polygon):
			return a
	return {}


# ------------------------------------------------------------------ helpers --

func _cell(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / CELL), floori(p.y / CELL))


func _build_hashes() -> void:
	for road in roads:
		var pts: PackedVector3Array = road.points
		var reach: float = road.width * 0.5 + road.sidewalk_width
		for s in pts.size() - 1:
			var a := Vector2(pts[s].x, pts[s].z)
			var b := Vector2(pts[s + 1].x, pts[s + 1].z)
			var lo := _cell(Vector2(minf(a.x, b.x) - reach, minf(a.y, b.y) - reach))
			var hi := _cell(Vector2(maxf(a.x, b.x) + reach, maxf(a.y, b.y) + reach))
			for cz in range(lo.y, hi.y + 1):
				for cx in range(lo.x, hi.x + 1):
					var key := Vector2i(cx, cz)
					if not _road_hash.has(key):
						_road_hash[key] = []
					_road_hash[key].append(Vector3i(road.id, s, 0))
	for i in buildings.size():
		var key := _cell(buildings[i].center)
		if not _bld_hash.has(key):
			_bld_hash[key] = []
		_bld_hash[key].append(i)


static func _read_json(path: String) -> Variant:
	var txt := FileAccess.get_file_as_string(path)
	if txt.is_empty():
		push_error("missing map file: " + path)
		return {}
	return JSON.parse_string(txt)
