class_name TerrainBuilder
extends RefCounted
## Terrain: visual mesh chunks (CHUNK x CHUNK metres) + square HeightMapShape3D tiles for collision.

const CHUNK := 64
## A chunk uses the coarsest grid (2, 4, 8 or 16 m) that stays this close to the 2 m heights,
## so flat sand costs a few triangles and only real relief gets the full grid.
const MAX_ERROR := 0.04       # under roads (they lie 6 cm above the ground)
const MAX_ERROR_OPEN := 0.08  # open ground: props and feet don't show a few centimetres
const MAX_ERROR_SEABED := 0.5 # chunks wholly underwater
## Made-up ground (outside every export, no road): sand and gravel with nothing exact to meet,
## so a looser fit; on the 11 x 7 km map this took the terrain from 7.0 to about 5 million
## vertices (feet and plants can sit up to this far off the drawn ground there).
const MAX_ERROR_MADE_UP := 0.2
const SKIRT := 0.6        # chunks of different grids meet with a hidden apron, no cracks


static func build(map: MapData, material: Material) -> Node3D:
	var root := Node3D.new()
	root.name = "Terrain"
	var span := int(CHUNK / map.step)
	# chunks a road crosses keep the tight fit
	var busy := {}
	for road in map.roads:
		var pts: PackedVector3Array = road.points
		var pad: float = road.width * 0.5 + road.sidewalk_width + 1.0
		for i in pts.size() - 1:
			var a := Vector2(pts[i].x, pts[i].z)
			var b := Vector2(pts[i + 1].x, pts[i + 1].z)
			var n := maxi(1, ceili(a.distance_to(b) / 4.0))
			for j in n + 1:
				var q := a.lerp(b, float(j) / n)
				for o: Vector2 in [Vector2(-pad, -pad), Vector2(pad, -pad), Vector2(-pad, pad), Vector2(pad, pad)]:
					var cc := floori(((q + o).x - map.origin.x) / map.step) / span
					var rr := floori(((q + o).y - map.origin.y) / map.step) / span
					busy[Vector2i(cc, rr)] = true
	for r0 in range(0, map.rows - 1, span):
		for c0 in range(0, map.cols - 1, span):
			var mi := MeshInstance3D.new()
			mi.name = "Chunk_%d_%d" % [c0 / span, r0 / span]
			var c1 := mini(c0 + span, map.cols - 1)
			var r1 := mini(r0 + span, map.rows - 1)
			var rect := Rect2(map.origin.x + c0 * map.step, map.origin.y + r0 * map.step,
				(c1 - c0) * map.step, (r1 - r0) * map.step)
			var made_up := true
			for f in map.export_frames:
				if f.intersects(rect, true):
					made_up = false
					break
			mi.mesh = _chunk_mesh(map, c0, r0, c1, r1, busy.has(Vector2i(c0 / span, r0 / span)), made_up)
			mi.material_override = material
			# gentle 30 m-DTM hills barely self-shadow; skipping the terrain in the shadow
			# pass is the single biggest GPU saving
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(mi)
	root.add_child(_collision(map))
	return root


static func _chunk_mesh(map: MapData, c0: int, r0: int, c1: int, r1: int, roads := true,
		made_up := false) -> ArrayMesh:
	# flat chunks (open sea bed, island plateaus) need only two triangles
	var lo := INF
	var hi := -INF
	for r in range(r0, r1 + 1):
		for c in range(c0, c1 + 1):
			lo = minf(lo, map.h(c, r))
			hi = maxf(hi, map.h(c, r))
	if hi - lo < 0.001:
		return _flat_mesh(map, c0, r0, c1, r1, lo)
	var tol := MAX_ERROR if roads else (MAX_ERROR_MADE_UP if made_up else MAX_ERROR_OPEN)
	if hi < map.sea_level - 1.5:
		tol = MAX_ERROR_SEABED
	var k := 1
	for kk in [16, 8, 4, 2]:
		if (c1 - c0) % kk == 0 and (r1 - r0) % kk == 0 and _error(map, c0, r0, c1, r1, kk, tol) < tol:
			k = kk
			break
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var idx := PackedInt32Array()
	var w := (c1 - c0) / k + 1
	var hgt := (r1 - r0) / k + 1
	for r in range(r0, r1 + 1, k):
		for c in range(c0, c1 + 1, k):
			_vert(map, c, r, 0.0, verts, normals)
	for r in hgt - 1:
		for c in w - 1:
			var i00 := r * w + c
			var i10 := i00 + 1
			var i01 := i00 + w
			var i11 := i01 + 1
			# same diagonal as MapData.height_at; clockwise seen from above = front face
			idx.append_array([i00, i10, i11, i00, i11, i01])
	# the skirt: each edge again, a little lower, joined to the edge
	var edges := [
		range(0, w),                                  # top row, left to right
		range(w - 1, w * hgt, w),                     # right column, down
		range(w * hgt - 1, w * (hgt - 1) - 1, -1),    # bottom row, right to left
		range(w * (hgt - 1), -1, -w),                 # left column, up
	]
	for e: Array in edges:
		var base := verts.size()
		for i: int in e:
			verts.append(verts[i] - Vector3(0, SKIRT, 0))
			normals.append(normals[i])
		for j in e.size() - 1:
			var a: int = e[j]
			var b: int = e[j + 1]
			# both windings: seen from either side the gap is filled (a few triangles)
			idx.append_array([a, base + j + 1, b, a, base + j, base + j + 1])
			idx.append_array([a, b, base + j + 1, a, base + j + 1, base + j])
	return _mesh(verts, normals, idx)


## The terrain shader works from world position and normal only: no UVs, and Godot's compressed
## vertex format (16-bit position and packed normal/tangent, 12 bytes a vertex against 24).
static func _mesh(verts: PackedVector3Array, normals: PackedVector3Array, idx: PackedInt32Array) -> ArrayMesh:
	var tangents := PackedFloat32Array()
	tangents.resize(normals.size() * 4)
	for i in normals.size():
		var t := Vector3.RIGHT - normals[i] * normals[i].x     # along +x, flattened onto the ground
		t = t.normalized() if t.length_squared() > 1e-6 else Vector3.FORWARD
		tangents[i * 4] = t.x
		tangents[i * 4 + 1] = t.y
		tangents[i * 4 + 2] = t.z
		tangents[i * 4 + 3] = 1.0
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = normals
	arr[Mesh.ARRAY_TANGENT] = tangents
	arr[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES)
	return mesh


static func _vert(map: MapData, c: int, r: int, drop: float, verts: PackedVector3Array,
		normals: PackedVector3Array) -> void:
	var x := map.origin.x + c * map.step
	var z := map.origin.y + r * map.step
	verts.append(Vector3(x, map.h(c, r) - drop, z))
	var dx := map.h(c + 1, r) - map.h(c - 1, r)
	var dz := map.h(c, r + 1) - map.h(c, r - 1)
	normals.append(Vector3(-dx, 2.0 * map.step, -dz).normalized())


## Largest height difference between the 2 m grid and a grid k times coarser (with the same
## triangle diagonals) over the chunk.
static func _error(map: MapData, c0: int, r0: int, c1: int, r1: int, k: int, tol: float) -> float:
	var worst := 0.0
	for R in range(r0, r1, k):
		for C in range(c0, c1, k):
			var h00 := map.h(C, R)
			var h10 := map.h(C + k, R)
			var h01 := map.h(C, R + k)
			var h11 := map.h(C + k, R + k)
			for dr in k + 1:
				var v := float(dr) / k
				for dc in k + 1:
					var u := float(dc) / k
					var h: float
					if u >= v:
						h = h00 + u * (h10 - h00) + v * (h11 - h10)
					else:
						h = h00 + v * (h01 - h00) + u * (h11 - h01)
					worst = maxf(worst, absf(h - map.h(C + dc, R + dr)))
					if worst >= tol:
						return worst
	return worst


static func _flat_mesh(map: MapData, c0: int, r0: int, c1: int, r1: int, y: float) -> ArrayMesh:
	var a := Vector3(map.origin.x + c0 * map.step, y, map.origin.y + r0 * map.step)
	var b := Vector3(map.origin.x + c1 * map.step, y, map.origin.y + r1 * map.step)
	var verts := PackedVector3Array([a, Vector3(b.x, y, a.z), b, Vector3(a.x, y, b.z)])
	var normals := PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP])
	return _mesh(verts, normals, PackedInt32Array([0, 1, 2, 0, 2, 3]))


## Square tiles of COLLISION_TILE samples (2^n + 1): Jolt builds its compact height field only
## for square height maps; anything else falls back to a triangle mesh (a 2049 x 2000 map took
## 1.3 GB against 0.2 GB square; the whole 3759 x 3521 map no longer fitted in memory). Tiles
## share their edge samples; past the map's edge they repeat its last row/column.
const COLLISION_TILE := 513


static func _collision(map: MapData) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "TerrainCollision"
	body.collision_layer = 1
	body.collision_mask = 0
	var n := COLLISION_TILE
	var span := n - 1
	var tiles_x := int(ceil(float(map.cols - 1) / span))
	var tiles_z := int(ceil(float(map.rows - 1) / span))
	for tz in tiles_z:
		for tx in tiles_x:
			var c0 := tx * span
			var r0 := tz * span
			var data := PackedFloat32Array()
			data.resize(n * n)
			for r in n:
				var rr := mini(r0 + r, map.rows - 1)
				var row_at := rr * map.cols
				for c in n:
					data[r * n + c] = map.heights[row_at + mini(c0 + c, map.cols - 1)]
			var shape := HeightMapShape3D.new()
			shape.map_width = n
			shape.map_depth = n
			shape.map_data = data
			var cs := CollisionShape3D.new()
			cs.name = "Shape_%d_%d" % [tx, tz]
			cs.shape = shape
			# HeightMapShape3D is centred on its node and uses 1 unit per sample.
			cs.position = Vector3(map.origin.x + (c0 + span * 0.5) * map.step, 0.0,
				map.origin.y + (r0 + span * 0.5) * map.step)
			cs.scale = Vector3(map.step, 1.0, map.step)
			body.add_child(cs)
	return body
