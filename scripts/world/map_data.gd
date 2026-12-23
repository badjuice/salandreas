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
var island_places: Array = []   # OSM towns, villages, localities off the core: {name, pos, type}
# neighbourhoods (tools/districts.py): {name, real, centroid: Vector2, area}; the mask is one
# byte per heightmap sample (0 = none, i + 1 = district i); spots = small named places
# {name, kind, pos: Vector2, radius} (plazas, pitches, pools)
var districts: Array = []
var district_mask: PackedByteArray
var spots: Array = []

# coast (coast.json): sea level, ring road loop, beach palms and the fishing port
var sea_level := 0.0
var coast_loop: Array = []   # {pos: Vector2, height, normal: Vector2, shore, beach, port} per loop point
var palms: PackedVector3Array
var port: Dictionary = {}    # see tools/coast.py; Vector2 fields: center, quay_mid, tangent, normal
var coast_mask_path := ""    # 1 = beach / sea bed (seaward of the ring road), L8 on the heightmap grid

# town details (tools/town.py): alley walls {a, b: Vector2, base, height, door} and the summit
# road wall {points: PackedVector3Array, height}
var alley_walls: Array = []
var summit_walls: Array = []
# development islands (tools/islands.py): {name, kind (gym/zoo/museum), center: Vector2,
# radii: Vector2, plateau (height), plateau_rel, outline: PackedVector2Array}; bridges
# {name, kind (suspension/foot), a, b: Vector3 (x, height, z), width}
var islands: Array = []
## The airport (tools/osm_ground.py), empty without one: name, runways [{ref, width, line}],
## taxiways [{ref, width, line}], aprons [PackedVector2Array], stands [{ref, line}],
## holding [{pos, dir}], paved [PackedVector2Array], aerodrome (PackedVector2Array);
## lines are PackedVector2Array in map x/z.
var airport: Dictionary = {}

## The whole island round the core (tools/island_base.py): an 8 m grid. The core (cols, rows,
## heights above: the 2 m exported map) sits on its lattice; the islets have 2 m patches.
class Grid:
	var cols: int
	var rows: int
	var step: float
	var origin: Vector2
	var heights: PackedFloat32Array
	var name := ""

	func rect() -> Rect2:
		return Rect2(origin, Vector2(cols - 1, rows - 1) * step)

	func h(c: int, r: int) -> float:
		return heights[clampi(r, 0, rows - 1) * cols + clampi(c, 0, cols - 1)]

	## Same triangulation as the terrain mesh (each cell split along its (0,0)-(1,1) diagonal).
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

var base: Grid               # null on a map without the island base
var patches: Array[Grid] = []
var core_rect := Rect2()     # the 2 m core (origin, size)
var ocean: PackedByteArray   # on the base grid: 1 = the open sea (not the crater floor)
var base_coast_mask_path := ""
var island_map_path := ""    # the whole island as a picture (island_map.png, base grid)
var island_outline: Array = []   # PackedVector2Array per coastline polygon (coast.json "outline")

static var _shared: MapData
static var _shared_lock := Mutex.new()


## The game's one copy of the map data (63 MB): loaded on first use, from any thread.
static func shared() -> MapData:
	_shared_lock.lock()
	if _shared == null:
		var m := MapData.new()
		m.load_dir("res://data/espargos")
		_shared = m
	_shared_lock.unlock()
	return _shared

var _airport_grown := {}     # margin -> [[Rect2, PackedVector2Array], ...]
var landcover_a_path := ""    # RGBA: sand, scrub, bare rock, quarry (osm_ground.py)
var landcover_b_path := ""    # RGBA: salt pan, farmland, wetland, shingle
var bridges: Array = []

var _road_hash := {}         # Vector2i -> Array[Vector3i(road, seg, 0)]
var _bld_hash := {}          # Vector2i -> Array[int]
var export_frames: Array[Rect2] = []   # each map export's square, in map x/z (as merged)
var export_names := PackedStringArray()  # ...and its topoexport code (e.g. "75B70B"), same order


## The square an export covers (x, z), or an empty Rect2 when the map has no such export.
func export_frame(code: String) -> Rect2:
	var i := export_names.find(code)
	return export_frames[i] if i >= 0 and i < export_frames.size() else Rect2()


func load_dir(dir: String) -> Error:
	var meta: Dictionary = _read_json(dir.path_join("meta.json"))
	if meta.is_empty():
		return ERR_FILE_NOT_FOUND
	cols = int(meta.cols)
	rows = int(meta.rows)
	step = float(meta.step)
	origin = Vector2(meta.origin[0], meta.origin[1])
	size = Vector2(meta.size[0], meta.size[1])
	export_frames.clear()
	for f in meta.get("export_frames", []):
		export_frames.append(Rect2(f[0], f[1], f[2] - f[0], f[3] - f[1]))
	export_names = PackedStringArray(meta.get("export_names", []))
	heights = FileAccess.get_file_as_bytes(dir.path_join("heightmap.bin")).to_float32_array()
	if heights.size() != cols * rows:
		push_error("heightmap size mismatch: %d vs %d" % [heights.size(), cols * rows])
		return ERR_INVALID_DATA
	core_rect = Rect2(origin, size)
	if meta.has("base") and FileAccess.file_exists(dir.path_join("base_height.bin")):
		base = _grid(meta.base, dir.path_join("base_height.bin"))
		var oimg := Image.load_from_file(ProjectSettings.globalize_path(dir.path_join("ocean_mask.png")))
		if oimg and oimg.get_width() == base.cols and oimg.get_height() == base.rows:
			oimg.convert(Image.FORMAT_L8)
			ocean = oimg.get_data()
		base_coast_mask_path = dir.path_join("base_coast_mask.png")
		island_map_path = dir.path_join("island_map.png")
	for pm in meta.get("patches", []):
		var g := _grid(pm, dir.path_join("patch_%s.bin" % pm.name))
		g.name = String(pm.name)
		patches.append(g)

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
			# other sections of a split block (church hall, police compound...): same look only
			"compound": bool(b.get("compound", false)),
			# tools/town.py: storeys, roof parapet height, recessed top floor, roof clutter
			"storeys": int(b.get("storeys", 0)), "parapet": float(b.get("parapet", 0.4)),
			"upper_height": float(b.get("upper_height", 0.0)), "roof": Array(b.get("roof", [])),
		}
		if b.has("upper"):
			var up := PackedVector2Array()
			for p in b.upper:
				up.append(Vector2(p[0], p[1]))
			bd.upper = up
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
			"name": String(r.get("name", "")), "building_density": float(r.get("building_density", 0.0)),
			# from OSM (osm_roads.py): one-way (1 along the points, -1 against), lanes, paint
			"oneway": int(r.get("oneway", 0)), "lanes": int(r.get("lanes", 0)),
			"markings": bool(r.get("markings", false)), "roundabout": bool(r.get("roundabout", false)),
			"surface": String(r.get("surface", "")), "crossings": _v2s(r.get("crossings", [])),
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
		for pl in lm.get("island_places", []):
			island_places.append({"name": String(pl.name), "type": String(pl.type), "pos": Vector2(pl.pos[0], pl.pos[1])})
	if FileAccess.file_exists(dir.path_join("districts.json")):
		var dj: Dictionary = _read_json(dir.path_join("districts.json"))
		for d in dj.get("districts", []):
			districts.append({"name": String(d.name), "real": bool(d.get("real", true)),
				"centroid": Vector2(d.centroid[0], d.centroid[1]), "area": float(d.area)})
		for sp in dj.get("spots", []):
			spots.append({"name": String(sp.name), "kind": String(sp.kind),
				"pos": Vector2(sp.pos[0], sp.pos[1]), "radius": float(sp.radius)})
		var img := Image.load_from_file(ProjectSettings.globalize_path(dir.path_join("districts.png")))
		if img and img.get_width() == cols and img.get_height() == rows:
			img.convert(Image.FORMAT_L8)
			district_mask = img.get_data()
	if FileAccess.file_exists(dir.path_join("coast.json")):
		_load_coast(_read_json(dir.path_join("coast.json")))
		coast_mask_path = dir.path_join("coast_mask.png")
	if FileAccess.file_exists(dir.path_join("walls.json")):
		for w in _read_json(dir.path_join("walls.json")):
			if w.type == "alley":
				alley_walls.append({"a": Vector2(w.a[0], w.a[1]), "b": Vector2(w.b[0], w.b[1]),
					"base": float(w.base), "height": float(w.height), "door": bool(w.get("door", false))})
			else:
				var pts := PackedVector3Array()
				for p in w.points:
					pts.append(Vector3(p[0], p[2], p[1]))
				summit_walls.append({"points": pts, "height": float(w.height)})
	if FileAccess.file_exists(dir.path_join("islands.json")):
		var isl: Dictionary = _read_json(dir.path_join("islands.json"))
		for i in isl.islands:
			var ol := PackedVector2Array()
			for p in i.outline:
				ol.append(Vector2(p[0], p[1]))
			islands.append({"name": String(i.name), "kind": String(i.kind), "center": Vector2(i.center[0], i.center[1]),
				"radii": Vector2(i.radii[0], i.radii[1]), "plateau": float(i.plateau),
				"plateau_rel": float(i.plateau_rel), "outline": ol})
		for b in isl.bridges:
			bridges.append({"name": String(b.name), "kind": String(b.kind), "width": float(b.width),
				"a": Vector3(b.a[0], b.a[2], b.a[1]), "b": Vector3(b.b[0], b.b[2], b.b[1])})
	if FileAccess.file_exists(dir.path_join("airport.json")):
		_load_airport(_read_json(dir.path_join("airport.json")))
	for k in ["a", "b"]:
		var lp := dir.path_join("landcover_%s.png" % k)
		if FileAccess.file_exists(lp):
			set("landcover_%s_path" % k, lp)
	StadiumBuilder.prepare(self)    # no houses inside the stadium, level ground under the stand
	_build_hashes()
	# the stadium car park (needs the road hash to find its patch of land)
	var lot := StadiumBuilder.parking_lot(self)
	if not lot.is_empty():
		var lc := Vector2.ZERO
		for q: Vector2 in lot.poly:
			lc += q
		areas.append({"kind": "parking", "name": "", "polygon": lot.poly, "center": lc / (lot.poly as PackedVector2Array).size()})
	return OK


static func _v2s(a: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for q in a:
		out.append(Vector2(q[0], q[1]))
	return out


func _load_airport(j: Dictionary) -> void:
	var v2 := func(arr: Array) -> PackedVector2Array:
		var out := PackedVector2Array()
		for p in arr:
			out.append(Vector2(p[0], p[1]))
		return out
	var lines := func(arr: Array) -> Array:
		var out := []
		for e in arr:
			var d := {"ref": String(e.get("ref", "")), "line": v2.call(e.line)}
			if e.has("width"):
				d.width = float(e.width)
			out.append(d)
		return out
	airport = {
		"name": String(j.get("name", "Aeroporto")), "iata": String(j.get("iata", "")),
		"runways": lines.call(j.get("runways", [])), "taxiways": lines.call(j.get("taxiways", [])),
		"stands": lines.call(j.get("stands", [])),
		"aprons": j.get("aprons", []).map(func(a: Array) -> PackedVector2Array: return v2.call(a)),
		"paved": j.get("paved", []).map(func(a: Array) -> PackedVector2Array: return v2.call(a)),
		"aerodrome": v2.call(j.get("aerodrome", [])),
		"holding": j.get("holding", []).map(func(h: Dictionary) -> Dictionary:
			return {"pos": Vector2(h.pos[0], h.pos[1]), "dir": Vector2(h.dir[0], h.dir[1])}),
	}


## Development island by kind ("gym", "zoo", "museum"), or an empty dictionary.
func island(kind: String) -> Dictionary:
	for i in islands:
		if i.kind == kind:
			return i
	return {}


## True on the flat plateau of a development island (grown by `margin` as a fraction).
func on_dev_island(p: Vector2, margin := 0.03) -> bool:
	for i in islands:
		var d: Vector2 = (p - i.center) / i.radii
		if d.length() < i.plateau_rel + margin:
			return true
	return false


## True within `margin` metres of a bridge deck (seen from above).
func near_bridge(p: Vector2, margin := 1.0) -> bool:
	for b in bridges:
		var q := Geometry2D.get_closest_point_to_segment(p, Vector2(b.a.x, b.a.z), Vector2(b.b.x, b.b.z))
		if q.distance_to(p) < b.width * 0.5 + margin:
			return true
	return false


## Half-size of the flat plateau of an island (an ellipse; this is the inscribed rectangle).
func island_flat_half(i: Dictionary) -> Vector2:
	return i.radii * i.plateau_rel * 0.7071


func _grid(m: Dictionary, path: String) -> Grid:
	var g := Grid.new()
	g.cols = int(m.cols)
	g.rows = int(m.rows)
	g.step = float(m.step)
	g.origin = Vector2(m.origin[0], m.origin[1])
	g.heights = FileAccess.get_file_as_bytes(path).to_float32_array()
	if g.heights.size() != g.cols * g.rows:
		push_error("%s: size mismatch" % path)
	return g


func _load_coast(c: Dictionary) -> void:
	sea_level = float(c.sea_level)
	for ol in c.get("outline", []):
		island_outline.append(_v2s(ol))
	for q in c.loop:
		coast_loop.append({"pos": Vector2(q[0], q[1]), "height": float(q[2]), "normal": Vector2(q[3], q[4]),
			"shore": float(q[5]), "port": float(q[6]), "beach": float(q[7])})
	for p in c.palms:
		palms.append(Vector3(p[0], p[1], p[2]))
	if c.get("port") != null:
		var pd: Dictionary = c.port
		port = {"height": float(pd.height), "apron": float(pd.apron), "depth": float(pd.depth),
			"half_length": float(pd.half_length), "road_edge": float(pd.road_edge), "index": int(pd.index)}
		for k in ["center", "quay_mid", "tangent", "normal"]:
			port[k] = Vector2(pd[k][0], pd[k][1])
		for k in ["inner", "quay"]:
			var line := PackedVector2Array()
			for q in pd[k]:
				line.append(Vector2(q[0], q[1]))
			port[k] = line
		places.append({"name": "Porto de Pesca", "type": "harbour", "pos": port.center})


## True inside the port apron (quay), grown by `margin`.
## On the airport's runway, taxiways or apron, or within margin metres of them.
func on_airport(p: Vector2, margin := 0.0) -> bool:
	if not _airport_grown.has(margin):
		var list := []
		for poly: PackedVector2Array in airport.get("paved", []):
			var grown: Array = [poly] if margin <= 0.0 else Geometry2D.offset_polygon(poly, margin)
			for g: PackedVector2Array in grown:
				var r := Rect2(g[0], Vector2.ZERO)
				for q in g:
					r = r.expand(q)
				list.append([r, g])
		_airport_grown[margin] = list
	for e: Array in _airport_grown[margin]:
		if (e[0] as Rect2).has_point(p) and Geometry2D.is_point_in_polygon(p, e[1]):
			return true
	return false


func in_port(p: Vector2, margin := 0.0) -> bool:
	if port.is_empty():
		return false
	if not port.has("_poly"):
		var poly := PackedVector2Array(port.inner)
		var quay: PackedVector2Array = port.quay
		for i in range(quay.size() - 1, -1, -1):
			poly.append(quay[i])
		port["_poly"] = poly
	if Geometry2D.is_point_in_polygon(p, port._poly):
		return true
	if margin > 0.0:
		var poly: PackedVector2Array = port._poly
		for k in poly.size():
			if Geometry2D.get_closest_point_to_segment(p, poly[k], poly[(k + 1) % poly.size()]).distance_to(p) < margin:
				return true
	return false


## Closed polygon at `field` ("shore" / "beach") distance seaward of the ring road centre line.
func coast_polygon(field: String, extra := 0.0) -> PackedVector2Array:
	var poly := PackedVector2Array()
	for q in coast_loop:
		poly.append(q.pos + q.normal * (q[field] + extra))
	return poly


# ------------------------------------------------------------------ terrain --

func h(c: int, r: int) -> float:
	return heights[clampi(r, 0, rows - 1) * cols + clampi(c, 0, cols - 1)]


## Terrain height at a world XZ point. Matches the terrain mesh triangulation exactly
## (each cell split along the (0,0)-(1,1) diagonal), so draped geometry never clips.
func height_at(x: float, z: float) -> float:
	if base != null and not core_rect.has_point(Vector2(x, z)):
		for g in patches:
			if g.rect().has_point(Vector2(x, z)):
				return g.height_at(x, z)
		return base.height_at(x, z)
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


## The whole world (the island base), or the core where there is none.
func world_rect() -> Rect2:
	return base.rect() if base != null else Rect2(origin, size)


func in_world(p: Vector2, margin := 0.0) -> bool:
	return world_rect().grow(-margin).has_point(p)


## Open sea at p: the water there is the sea's (the crater floor and the salt pans lie below the
## sea level but hold no sea). Without the island base: everywhere.
func is_ocean(p: Vector2) -> bool:
	if base == null or ocean.is_empty():
		return true
	var c := clampi(roundi((p.x - base.origin.x) / base.step), 0, base.cols - 1)
	var r := clampi(roundi((p.y - base.origin.y) / base.step), 0, base.rows - 1)
	# the 8 m mask grown by a cell: the water's edge is the sea's
	for dr in [-1, 0, 1]:
		for dc in [-1, 0, 1]:
			var rr := clampi(r + dr, 0, base.rows - 1)
			var cc := clampi(c + dc, 0, base.cols - 1)
			if ocean[rr * base.cols + cc] > 127:
				return true
	return false


## The core (the 2 m exported map with its buildings and roads).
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


## Road paint at p (on road `own`, running along `t`) would lie on a junction: on the surface of
## a road that crosses this one and is at least as important. Continuations of the same street
## (lying along it) and smaller side streets don't stop the lines.
func paint_blocked(p: Vector2, own: int, t: Vector2, clear: float) -> bool:
	var rank := func(r: Dictionary) -> float:
		return (2.0 if r["class"] == "major" else (1.0 if r["class"] == "minor" else 0.0)) + float(r.width) * 0.01
	var mine: float = rank.call(roads[own])
	var cell := _cell(p)
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			for e in _road_hash.get(cell + Vector2i(dx, dz), []):
				if e.x == own:
					continue
				var road: Dictionary = roads[e.x]
				var a: Vector3 = road.points[e.y]
				var b: Vector3 = road.points[e.y + 1]
				var a2 := Vector2(a.x, a.z)
				var b2 := Vector2(b.x, b.z)
				var q := Geometry2D.get_closest_point_to_segment(p, a2, b2)
				if p.distance_to(q) - float(road.width) * 0.5 >= clear:
					continue
				var d := (b2 - a2)
				if d.length() > 0.01 and absf(d.normalized().dot(t)) > 0.94:
					continue
				if float(rank.call(road)) >= mine:
					return true
	return false


## Index of the road whose surface is nearest to p (or -1 when none is within a cell).
func nearest_road(p: Vector2, exclude := -1) -> int:
	var best := INF
	var out := -1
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
				var c: float = p.distance_to(q) - float(road.width) * 0.5
				if c < best:
					best = c
					out = e.x
	return out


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


## Index of the neighbourhood at p, or -1 (sea, islets).
func district_at(p: Vector2) -> int:
	if district_mask.is_empty():
		return -1
	var c := int(round((p.x - origin.x) / step))
	var r := int(round((p.y - origin.y) / step))
	if c < 0 or r < 0 or c >= cols or r >= rows:
		return -1
	return district_mask[r * cols + c] - 1
