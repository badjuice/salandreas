class_name RoadGraph
extends Node
## The road network for traffic and pedestrians, baked into the world scene (bake_world.gd):
## every road's centre line, width, sidewalks and class. At runtime a spatial hash of the
## vertices answers "where does this road continue?" (any other road within JOIN of an end),
## so cars and pedestrians can walk the network without a hand-made graph.
##   lane_point(road, s, offset)    a point at distance s along the road, offset to the right
##                                  of the travel direction (negative offset: left)
##   continuations(road, end)       [road, start_s, dir] candidates at an end of a road

const JOIN := 6.0
const CELL := 16.0
enum Kind { MAJOR, MINOR, PATH, UNKNOWN, RING }

@export var pts: PackedVector3Array           # all road points, road after road
@export var starts: PackedInt32Array          # first point of each road in pts (plus a final end)
@export var widths: PackedFloat32Array
@export var sidewalks: PackedFloat32Array     # sidewalk width per side (0: none)
@export var kinds: PackedByteArray
@export var oneway: PackedInt32Array          # 0 two-way, 1 one-way along the points, -1 against

var _len: PackedFloat32Array                  # cumulative length per point (along its road)
var _hash := {}                               # Vector2i -> [point index...]
var _road_of: PackedInt32Array


static func build(map: MapData) -> RoadGraph:
	var g := RoadGraph.new()
	g.name = "RoadGraph"
	var kinds_map := {"major": Kind.MAJOR, "minor": Kind.MINOR, "path": Kind.PATH, "unknown": Kind.UNKNOWN}
	for road in map.roads:
		var p: PackedVector3Array = road.points
		if p.size() < 2:
			continue
		g.starts.append(g.pts.size())
		g.pts.append_array(follow_ground(map, p))
		g.widths.append(float(road.width))
		g.sidewalks.append(float(road.get("sidewalk_width", 0.0)) if road.get("sidewalk", false) else 0.0)
		var k: int = Kind.RING if String(road.get("name", "")) == "Avenida Marginal" else int(kinds_map.get(String(road["class"]), Kind.UNKNOWN))
		g.kinds.append(k)
		g.oneway.append(int(road.get("oneway", 0)))
	g.starts.append(g.pts.size())
	return g


const RESAMPLE := 8.0       # m: long straight stretches get points this often...


## ...lifted onto the ground where the straight line between two far vertices would run under
## a hump (the road's mesh is draped on the terrain; a lane point under it puts whoever is placed
## there inside the hill). Never lowered: bridges and causeways keep their heights.
static func follow_ground(map: MapData, p: PackedVector3Array) -> PackedVector3Array:
	var out := PackedVector3Array([p[0]])
	for i in p.size() - 1:
		var a := p[i]
		var b := p[i + 1]
		var n := int(Vector2(b.x - a.x, b.z - a.z).length() / RESAMPLE)
		for k in range(1, n + 1):
			var q := a.lerp(b, float(k) / (n + 1))
			q.y = maxf(q.y, map.height_at(q.x, q.z) + RoadBuilder.ROAD_LIFT)
			out.append(q)
		out.append(b)
	return out


func _ready() -> void:
	_index()


func road_count() -> int:
	return starts.size() - 1


func _index() -> void:
	_len.resize(pts.size())
	_road_of.resize(pts.size())
	for r in road_count():
		var acc := 0.0
		for i in range(starts[r], starts[r + 1]):
			if i > starts[r]:
				acc += pts[i].distance_to(pts[i - 1])
			_len[i] = acc
			_road_of[i] = r
			var c := Vector2i(floori(pts[i].x / CELL), floori(pts[i].z / CELL))
			if not _hash.has(c):
				_hash[c] = []
			_hash[c].append(i)


func length(r: int) -> float:
	return _len[starts[r + 1] - 1]


func is_drivable(r: int) -> bool:
	return kinds[r] != Kind.PATH and widths[r] >= 4.5


## Point and tangent at distance s along road r (s is clamped to the road).
func sample(r: int, s: float) -> Array:
	var a := starts[r]
	var b := starts[r + 1] - 1
	s = clampf(s, 0.0, _len[b])
	var lo := a
	var hi := b
	while hi - lo > 1:
		var mid := (lo + hi) >> 1
		if _len[mid] <= s:
			lo = mid
		else:
			hi = mid
	var seg := maxf(_len[hi] - _len[lo], 1e-4)
	var t := (s - _len[lo]) / seg
	var p := pts[lo].lerp(pts[hi], t)
	var tan := (pts[hi] - pts[lo])
	tan.y = 0.0
	return [p, tan.normalized() if tan.length() > 1e-4 else Vector3.FORWARD]


## Point at distance s, travelling in direction dir (+1 along the points, -1 against them),
## `offset` metres to the right of the travel direction.
func lane_point(r: int, s: float, dir: int, offset: float) -> Vector3:
	var st := sample(r, s)
	var t: Vector3 = st[1] * float(dir)
	var right := Vector3(-t.z, 0, t.x)
	return (st[0] as Vector3) + right * offset


func tangent(r: int, s: float, dir: int) -> Vector3:
	return (sample(r, s)[1] as Vector3) * float(dir)


## Distance along road r of the point on it nearest to p (horizontal), searching around
## `hint` (within `window` metres) so a road that doubles back doesn't confuse it.
func project(r: int, p: Vector3, hint := -1.0, window := 40.0) -> float:
	var best_s := 0.0
	var best_d := INF
	var q := Vector2(p.x, p.z)
	for i in range(starts[r], starts[r + 1] - 1):
		if hint >= 0.0 and (_len[i + 1] < hint - window or _len[i] > hint + window):
			continue
		var a := Vector2(pts[i].x, pts[i].z)
		var b := Vector2(pts[i + 1].x, pts[i + 1].z)
		var ab := b - a
		var t := clampf((q - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
		var d := q.distance_squared_to(a + ab * t)
		if d < best_d:
			best_d = d
			best_s = lerpf(_len[i], _len[i + 1], t)
	return best_s


## May a vehicle travel road r in direction dir? (One-way streets only one way.)
func allowed(r: int, dir: int) -> bool:
	return oneway.is_empty() or oneway[r] == 0 or oneway[r] == dir


## A vehicle's lane: metres right of the centre line. A one-way street with room for one car
## is driven down the middle.
func lane_offset(r: int) -> float:
	if not oneway.is_empty() and oneway[r] != 0 and widths[r] < 7.0:
		return 0.0
	return clampf(widths[r] * 0.25, 1.3, 2.4)


## Where can we go from the end of road r reached travelling in dir? [[road, s, dir], ...]
## vehicles: leave out the wrong way down one-way streets.
func continuations(r: int, dir: int, vehicles := false) -> Array:
	var end_i := starts[r + 1] - 1 if dir > 0 else starts[r]
	var p := pts[end_i]
	var out := []
	var seen := {}
	var c0 := Vector2i(floori(p.x / CELL), floori(p.z / CELL))
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			for i: int in _hash.get(c0 + Vector2i(dx, dz), []):
				var rr := _road_of[i]
				if rr == r or seen.has(rr) or pts[i].distance_to(p) > JOIN:
					continue
				seen[rr] = true
				var s := _len[i]
				if s < length(rr) - 2.0 and (not vehicles or allowed(rr, 1)):
					out.append([rr, s, 1])
				if s > 2.0 and (not vehicles or allowed(rr, -1)):
					out.append([rr, s, -1])
	return out


## Nearest road point to p: [road, s, distance]; road -1 when nothing within max_d.
func nearest(p: Vector3, max_d := 40.0, drivable_only := false) -> Array:
	var best := [-1, 0.0, INF]
	var c0 := Vector2i(floori(p.x / CELL), floori(p.z / CELL))
	var rad := ceili(max_d / CELL)
	for dz in range(-rad, rad + 1):
		for dx in range(-rad, rad + 1):
			for i: int in _hash.get(c0 + Vector2i(dx, dz), []):
				var rr := _road_of[i]
				if drivable_only and not is_drivable(rr):
					continue
				var d := Vector2(pts[i].x - p.x, pts[i].z - p.z).length()
				if d < best[2] and d <= max_d:
					best = [rr, _len[i], d]
	return best


## Road points in a ring around p (spawning): [[road, s], ...]
func points_between(p: Vector3, r_min: float, r_max: float) -> Array:
	var out := []
	var c0 := Vector2i(floori(p.x / CELL), floori(p.z / CELL))
	var rad := ceili(r_max / CELL)
	for dz in range(-rad, rad + 1):
		for dx in range(-rad, rad + 1):
			for i: int in _hash.get(c0 + Vector2i(dx, dz), []):
				var d := Vector2(pts[i].x - p.x, pts[i].z - p.z).length()
				if d >= r_min and d <= r_max:
					out.append([_road_of[i], _len[i]])
	return out
