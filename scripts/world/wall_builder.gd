class_name WallBuilder
extends RefCounted
## Walls from tools/town.py:
##  - alley walls: rendered block walls (too high to vault or grab) closing the narrow gaps
##    between houses of a row, some with a locked metal door
##  - the low stone wall along the downhill side of the track up Monte Curral
##  - ladders up to the roofs of some low houses (the player climbs them)
## Merged per 64 m chunk with trimesh collision.

const CHUNK := 64.0
const ALLEY_THICK := 0.25
const SUMMIT_THICK := 0.45
const SINK := 0.4
const LADDERS := 40


static func build(map: MapData, mats: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "Walls"
	var chunks := {}
	for w in map.alley_walls:
		var mb := _chunk(chunks, (w.a + w.b) * 0.5, mats)
		_alley(mb, w, mats)
	for w in map.summit_walls:
		var pts: PackedVector3Array = w.points
		for i in pts.size() - 1:
			var mb := _chunk(chunks, Vector2(pts[i].x, pts[i].z), mats)
			_stone_segment(mb, pts[i], pts[i + 1], w.height, mats.stone_wall, mats.stone_cap)
	var n_ladders := _ladders(map, mats, chunks, root)
	for key in chunks:
		var mb: MeshBuilder = chunks[key]
		var mi := MeshInstance3D.new()
		mi.name = "Walls_%d_%d" % [key.x, key.y]
		mi.mesh = mb.commit()
		mi.visibility_range_end = 500.0
		root.add_child(mi)
		var body := mb.make_collision_body("Collision_%d_%d" % [key.x, key.y])
		if body:
			root.add_child(body)
	print("[bake] walls: %d alley walls, %d summit wall pieces, %d roof ladders" % [map.alley_walls.size(),
		map.summit_walls.reduce(func(acc, w): return acc + w.points.size() - 1, 0), n_ladders])
	return root


static func _chunk(chunks: Dictionary, p: Vector2, mats: Dictionary) -> MeshBuilder:
	var key := Vector2i(floori(p.x / CHUNK), floori(p.y / CHUNK))
	if not chunks.has(key):
		chunks[key] = MeshBuilder.new()
	return chunks[key]


static func _alley(mb: MeshBuilder, w: Dictionary, mats: Dictionary) -> void:
	var a: Vector2 = w.a
	var b: Vector2 = w.b
	var len := a.distance_to(b)
	var right := (b - a) / len
	var mid := (a + b) * 0.5
	var y0: float = w.base - SINK
	var h: float = w.height + SINK
	LandmarkBuilder._box(mb, mats.wall_block, Vector3(mid.x, y0, mid.y), Vector3(len, h, ALLEY_THICK), right, true)
	LandmarkBuilder._box(mb, mats.stone_cap, Vector3(mid.x, y0 + h, mid.y), Vector3(len + 0.04, 0.08, ALLEY_THICK + 0.08), right, true)
	if w.door:
		var fwd := Vector2(-right.y, right.x)
		for s: float in [-1.0, 1.0]:
			var p: Vector2 = mid + fwd * s * (ALLEY_THICK * 0.5 + 0.02)
			LandmarkBuilder._box(mb, mats.door_metal, Vector3(p.x, w.base, p.y), Vector3(minf(1.1, len - 0.4), 2.1, 0.04), right, false)


## A piece of dry-stone wall between two ground points, top following the ground.
static func _stone_segment(mb: MeshBuilder, p0: Vector3, p1: Vector3, height: float, mat: Material, cap: Material) -> void:
	var d := Vector2(p1.x - p0.x, p1.z - p0.z)
	var len := d.length()
	if len < 0.05:
		return
	d /= len
	var n := Vector2(-d.y, d.x) * SUMMIT_THICK * 0.5
	var ext := d * 0.12      # overlap the neighbours: no cracks at bends
	var a := Vector2(p0.x, p0.z) - ext
	var b := Vector2(p1.x, p1.z) + ext
	var ta := p0.y + height
	var tb := p1.y + height
	var ba := p0.y - SINK
	var bb := p1.y - SINK
	var c := [a - n, b - n, b + n, a + n]
	var tops := [ta, tb, tb, ta]
	var bots := [ba, bb, bb, ba]
	var n3 := Vector3(n.x, 0, n.y).normalized()
	var d3 := Vector3(d.x, 0, d.y)
	# sides
	mb.add_quad(mat, Vector3(c[0].x, tops[0], c[0].y), Vector3(c[1].x, tops[1], c[1].y),
		Vector3(c[1].x, bots[1], c[1].y), Vector3(c[0].x, bots[0], c[0].y), -n3,
		Vector2(0, 0), Vector2(len, 0), Vector2(len, height), Vector2(0, height), true)
	mb.add_quad(mat, Vector3(c[3].x, tops[3], c[3].y), Vector3(c[2].x, tops[2], c[2].y),
		Vector3(c[2].x, bots[2], c[2].y), Vector3(c[3].x, bots[3], c[3].y), n3,
		Vector2(0, 0), Vector2(len, 0), Vector2(len, height), Vector2(0, height), true)
	# ends (hidden at bends, needed at the two ends of the wall)
	mb.add_quad(mat, Vector3(c[0].x, tops[0], c[0].y), Vector3(c[3].x, tops[3], c[3].y),
		Vector3(c[3].x, bots[3], c[3].y), Vector3(c[0].x, bots[0], c[0].y), -d3)
	mb.add_quad(mat, Vector3(c[1].x, tops[1], c[1].y), Vector3(c[2].x, tops[2], c[2].y),
		Vector3(c[2].x, bots[2], c[2].y), Vector3(c[1].x, bots[1], c[1].y), d3)
	# cap
	var up := Vector3.ZERO   # cap colour on the top face (sloped with the ground)
	mb.add_quad(cap, Vector3(c[0].x, tops[0], c[0].y) + up, Vector3(c[1].x, tops[1], c[1].y) + up,
		Vector3(c[2].x, tops[2], c[2].y) + up, Vector3(c[3].x, tops[3], c[3].y) + up, Vector3.UP,
		Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, true)


## Ladders on the longest free wall of some one- and two-storey houses (roof access).
static func _ladders(map: MapData, mats: Dictionary, chunks: Dictionary, root: Node3D) -> int:
	var node := Node3D.new()
	node.name = "Ladders"
	root.add_child(node)
	var count := 0
	for b in map.buildings:
		if count >= LADDERS:
			break
		if b.storeys < 1 or b.storeys > 2 or b.has("upper") or b.feature != "" or absi(hash(b.id * 31)) % 9 != 0:
			continue
		var fp: PackedVector2Array = b.footprint
		var ccw := BuildingBuilder._signed_area(fp) > 0.0
		var best := -1
		var best_len := 3.0
		for i in fp.size():
			var a := fp[i]
			var c := fp[(i + 1) % fp.size()]
			var len := a.distance_to(c)
			if len <= best_len:
				continue
			var d := (c - a) / len
			var n := Vector2(d.y, -d.x) if ccw else Vector2(-d.y, d.x)
			var out := (a + c) * 0.5 + n * 1.2
			if map.inside_building(out, 0.6) or map.road_clearance(out, true) < 0.5:
				continue
			best = i
			best_len = len
		if best < 0:
			continue
		var a := fp[best]
		var c := fp[(best + 1) % fp.size()]
		var d := (c - a).normalized()
		var n := Vector2(d.y, -d.x) if ccw else Vector2(-d.y, d.x)
		var foot := a.lerp(c, 0.3)
		var gy := map.height_at(foot.x + n.x * 0.4, foot.y + n.y * 0.4)
		var mb := _chunk(chunks, foot, mats)
		DevKit.ladder(mb, node, mats, Vector3(foot.x, gy, foot.y), Vector3(n.x, 0, n.y), b.top_ground + b.height)
		count += 1
	return count
