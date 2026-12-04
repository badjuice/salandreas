class_name TerrainBuilder
extends RefCounted
## Terrain: visual mesh chunks (CHUNK x CHUNK metres) + one HeightMapShape3D for collision.

const CHUNK := 64


static func build(map: MapData, material: Material) -> Node3D:
	var root := Node3D.new()
	root.name = "Terrain"
	var span := int(CHUNK / map.step)
	for r0 in range(0, map.rows - 1, span):
		for c0 in range(0, map.cols - 1, span):
			var mi := MeshInstance3D.new()
			mi.name = "Chunk_%d_%d" % [c0 / span, r0 / span]
			mi.mesh = _chunk_mesh(map, c0, r0, mini(c0 + span, map.cols - 1), mini(r0 + span, map.rows - 1))
			mi.material_override = material
			# gentle 30 m-DTM hills barely self-shadow; skipping the terrain in the shadow
			# pass is the single biggest GPU saving
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(mi)
	root.add_child(_collision(map))
	return root


static func _chunk_mesh(map: MapData, c0: int, r0: int, c1: int, r1: int) -> ArrayMesh:
	# flat chunks (open sea bed, island plateaus) need only two triangles
	var lo := INF
	var hi := -INF
	for r in range(r0, r1 + 1):
		for c in range(c0, c1 + 1):
			lo = minf(lo, map.h(c, r))
			hi = maxf(hi, map.h(c, r))
	if hi - lo < 0.001:
		return _flat_mesh(map, c0, r0, c1, r1, lo)
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	var w := c1 - c0 + 1
	for r in range(r0, r1 + 1):
		for c in range(c0, c1 + 1):
			var x := map.origin.x + c * map.step
			var z := map.origin.y + r * map.step
			verts.append(Vector3(x, map.h(c, r), z))
			var dx := map.h(c + 1, r) - map.h(c - 1, r)
			var dz := map.h(c, r + 1) - map.h(c, r - 1)
			normals.append(Vector3(-dx, 2.0 * map.step, -dz).normalized())
			uvs.append(Vector2(x, z))
	for r in range(r1 - r0):
		for c in range(c1 - c0):
			var i00 := r * w + c
			var i10 := i00 + 1
			var i01 := i00 + w
			var i11 := i01 + 1
			# same diagonal as MapData.height_at; clockwise seen from above = front face
			idx.append_array([i00, i10, i11, i00, i11, i01])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = normals
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return mesh


static func _flat_mesh(map: MapData, c0: int, r0: int, c1: int, r1: int, y: float) -> ArrayMesh:
	var a := Vector3(map.origin.x + c0 * map.step, y, map.origin.y + r0 * map.step)
	var b := Vector3(map.origin.x + c1 * map.step, y, map.origin.y + r1 * map.step)
	var verts := PackedVector3Array([a, Vector3(b.x, y, a.z), b, Vector3(a.x, y, b.z)])
	var uvs := PackedVector2Array([Vector2(a.x, a.z), Vector2(b.x, a.z), Vector2(b.x, b.z), Vector2(a.x, b.z)])
	var normals := PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = normals
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return mesh


static func _collision(map: MapData) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "TerrainCollision"
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := HeightMapShape3D.new()
	shape.map_width = map.cols
	shape.map_depth = map.rows
	shape.map_data = map.heights
	var cs := CollisionShape3D.new()
	cs.name = "Shape"
	cs.shape = shape
	# HeightMapShape3D is centred on its node and uses 1 unit per sample.
	cs.position = Vector3(map.origin.x + (map.cols - 1) * 0.5 * map.step, 0.0,
		map.origin.y + (map.rows - 1) * 0.5 * map.step)
	cs.scale = Vector3(map.step, 1.0, map.step)
	body.add_child(cs)
	return body
