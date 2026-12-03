class_name BuildingBuilder
extends RefCounted
## Extrudes building footprints into simple boxes-with-flat-roofs, merged per chunk,
## with trimesh collision per chunk.

const CHUNK := 64.0
const SINK := 0.5          # walls start this far below the lowest ground under the footprint
const WALL_TILE := 3.0     # metres per texture repeat on walls (one storey / one window)
const PARAPET := 0.4


## kind_walls: building kind (police, hospital, church...) -> wall material, overriding the
## random pick. Extras for landmark buildings (signs, towers...) come from LandmarkBuilder.
static func build(map: MapData, wall_mats: Array, roof_mat: Material, kind_walls := {}) -> Node3D:
	var root := Node3D.new()
	root.name = "Buildings"
	var chunks := {}
	for b in map.buildings:
		var key := Vector2i(floori(b.center.x / CHUNK), floori(b.center.y / CHUNK))
		if not chunks.has(key):
			chunks[key] = MeshBuilder.new()
			chunks[key].planar_uv = {roof_mat: true}
		var wall: Material = wall_mats[absi(hash(b.id * 7919)) % wall_mats.size()]
		if kind_walls.has(b.kind):
			wall = kind_walls[b.kind]
		_building(chunks[key], b, wall, roof_mat)
	for key in chunks:
		var mb: MeshBuilder = chunks[key]
		var mi := MeshInstance3D.new()
		mi.name = "Buildings_%d_%d" % [key.x, key.y]
		mi.mesh = mb.commit()
		root.add_child(mi)
		var body := mb.make_collision_body("Collision_%d_%d" % [key.x, key.y])
		root.add_child(body)
	return root


static func _signed_area(fp: PackedVector2Array) -> float:
	var a := 0.0
	for i in fp.size():
		var p := fp[i]
		var q := fp[(i + 1) % fp.size()]
		a += p.x * q.y - q.x * p.y
	return a * 0.5


static func _building(mb: MeshBuilder, b: Dictionary, wall: Material, roof: Material) -> void:
	var fp: PackedVector2Array = b.footprint
	var y0: float = b.base - SINK
	var y1: float = b.top_ground + b.height
	var ccw := _signed_area(fp) > 0.0
	var u := 0.0
	for i in fp.size():
		var a := fp[i]
		var c := fp[(i + 1) % fp.size()]
		var len := a.distance_to(c)
		if len < 0.01:
			continue
		var d := (c - a) / len
		var n2 := Vector2(d.y, -d.x) if ccw else Vector2(-d.y, d.x)
		var n := Vector3(n2.x, 0, n2.y)
		var u1 := u + len / WALL_TILE
		# v measured down from the roof line so window rows line up on every wall
		var v_top := 0.0
		var v_bot := (y1 - y0) / WALL_TILE
		# u runs against the edge direction so textures read correctly from outside
		mb.add_quad(wall,
			Vector3(a.x, y1, a.y), Vector3(c.x, y1, c.y), Vector3(c.x, y0, c.y), Vector3(a.x, y0, a.y), n,
			Vector2(-u, v_top), Vector2(-u1, v_top), Vector2(-u1, v_bot), Vector2(-u, v_bot), true)
		# low parapet around the roof (inner face)
		var yp := y1 + PARAPET
		mb.add_quad(wall,
			Vector3(a.x, yp, a.y), Vector3(c.x, yp, c.y), Vector3(c.x, y1, c.y), Vector3(a.x, y1, a.y), n,
			Vector2(-u, -PARAPET / WALL_TILE), Vector2(-u1, -PARAPET / WALL_TILE), Vector2(-u1, 0), Vector2(-u, 0), true)
		var inset := n2 * -0.2
		var ai := a + inset
		var ci := c + inset
		mb.add_quad(roof,
			Vector3(a.x, yp, a.y), Vector3(c.x, yp, c.y), Vector3(ci.x, yp, ci.y), Vector3(ai.x, yp, ai.y), Vector3.UP)
		mb.add_quad(roof,
			Vector3(ai.x, yp, ai.y), Vector3(ci.x, yp, ci.y), Vector3(ci.x, y1, ci.y), Vector3(ai.x, y1, ai.y), -n)
		u = u1
	# flat roof
	var tri := Geometry2D.triangulate_polygon(fp)
	if tri.is_empty():
		var hull := Geometry2D.convex_hull(fp)
		hull.remove_at(hull.size() - 1)
		fp = hull
		tri = Geometry2D.triangulate_polygon(fp)
	for k in range(0, tri.size(), 3):
		var p0 := fp[tri[k]]
		var p1 := fp[tri[k + 1]]
		var p2 := fp[tri[k + 2]]
		mb.add_tri(roof, Vector3(p0.x, y1, p0.y), Vector3(p1.x, y1, p1.y), Vector3(p2.x, y1, p2.y), Vector3.UP,
			Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, true)
