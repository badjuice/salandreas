class_name SeaBuilder
extends RefCounted
## The sea around the island: a finely subdivided water surface around the map (vertex waves)
## with a flat skirt out to the horizon. The surface is two-sided so it can be seen from below
## when diving. (_wade_wall, the old invisible wall in the water, is kept for reference.)

const GRID_STEP := 5.0          # water vertex spacing near the island (m)
const LAND_CLEAR := 4.0         # water mesh stops where the ground is this far above the sea
const GRID_MARGIN := 60.0       # fine grid reaches this far beyond the heightmap
const HORIZON := 6000.0         # flat skirt half-size
const WADE_DEPTH_GAP := 5.0     # wall this far past the shoreline (water ~1 m deep there)
const QUAY_GAP := 0.4           # wall this far past the quay edge
const WALL_HEIGHT := 60.0


static func build(map: MapData, mat: Material, pier_gaps: Array = []) -> Node3D:
	var root := Node3D.new()
	root.name = "Sea"
	var mi := MeshInstance3D.new()
	mi.name = "Water"
	mi.mesh = _water_mesh(map, mat)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position.y = map.sea_level
	# the vertex shader displaces the surface a little: grow the culling box to match
	mi.extra_cull_margin = 2.0
	root.add_child(mi)
	# no wall in the water any more: the player swims and dives (the map edge stops them)
	return root


## Heights as a half-float texture for the water shader (depth = sea level - terrain; a few
## cm of precision is plenty for the water's colour and foam, and it halves the file).
static func height_texture(map: MapData) -> ImageTexture:
	var img := Image.create_from_data(map.cols, map.rows, false, Image.FORMAT_RF, map.heights.to_byte_array())
	img.convert(Image.FORMAT_RH)
	return ImageTexture.create_from_image(img)


static func _water_mesh(map: MapData, mat: Material) -> ArrayMesh:
	var lo := map.origin - Vector2.ONE * GRID_MARGIN
	var hi := map.origin + map.size + Vector2.ONE * GRID_MARGIN
	var nx := int(ceil((hi.x - lo.x) / GRID_STEP))
	var nz := int(ceil((hi.y - lo.y) / GRID_STEP))
	hi = lo + Vector2(nx, nz) * GRID_STEP
	var verts := PackedVector3Array()
	var idx := PackedInt32Array()
	for r in nz + 1:
		for c in nx + 1:
			verts.append(Vector3(lo.x + c * GRID_STEP, 0.0, lo.y + r * GRID_STEP))
	# no water under dry land (it can't be seen there): a quad stays when any corner's ground is
	# within LAND_CLEAR of the sea surface
	var dry := func(v: Vector3) -> bool:
		return map.contains(Vector2(v.x, v.z)) and map.height_at(v.x, v.z) > map.sea_level + LAND_CLEAR
	var is_dry := PackedByteArray()
	is_dry.resize(verts.size())
	for i in verts.size():
		is_dry[i] = 1 if dry.call(verts[i]) else 0
	for r in nz:
		for c in nx:
			var i := r * (nx + 1) + c
			if is_dry[i] and is_dry[i + 1] and is_dry[i + nx + 1] and is_dry[i + nx + 2]:
				continue
			idx.append_array([i, i + 1, i + nx + 2, i, i + nx + 2, i + nx + 1])
	# drop the vertices no quad uses any more
	var remap := PackedInt32Array()
	remap.resize(verts.size())
	remap.fill(-1)
	var kept := PackedVector3Array()
	for j in idx.size():
		var v := idx[j]
		if remap[v] < 0:
			remap[v] = kept.size()
			kept.append(verts[v])
		idx[j] = remap[v]
	verts = kept
	# skirt: 8 flat quads from the fine grid's border out to the horizon (the shader stops
	# displacing before the grid border, so there are no cracks)
	var H := HORIZON
	var xs := [-H, lo.x, hi.x, H]
	var zs := [-H, lo.y, hi.y, H]
	for j in 3:
		for i in 3:
			if i == 1 and j == 1:
				continue
			var b := verts.size()
			verts.append(Vector3(xs[i], 0, zs[j]))
			verts.append(Vector3(xs[i + 1], 0, zs[j]))
			verts.append(Vector3(xs[i + 1], 0, zs[j + 1]))
			verts.append(Vector3(xs[i], 0, zs[j + 1]))
			idx.append_array([b, b + 1, b + 2, b, b + 2, b + 3])
	var normals := PackedVector3Array()
	normals.resize(verts.size())
	normals.fill(Vector3.UP)
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = normals
	arr[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	mesh.surface_set_material(0, mat)
	return mesh


## Invisible wall along the coast. pier_gaps: [origin, axis (seaward), half width, length] per
## jetty: the wall is cut exactly where it crosses a jetty (the jetty has its own railings).
static func _wade_wall(map: MapData, pier_gaps: Array) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "CoastWall"
	body.collision_layer = 1
	body.collision_mask = 0
	var line := PackedVector2Array()
	for q in map.coast_loop:
		var off: float = q.shore + lerpf(WADE_DEPTH_GAP, QUAY_GAP, q.port)
		line.append(q.pos + q.normal * off)
	var n := line.size()
	for i in n:
		var a := line[i]
		var b := line[(i + 1) % n]
		# parameter intervals [t0, t1] of a->b to keep
		var keep := [Vector2(0.0, 1.0)]
		for g in pier_gaps:
			var o: Vector2 = g[0]
			var ax: Vector2 = g[1]
			var side := Vector2(-ax.y, ax.x)
			var hw: float = g[2]
			var sa := (a - o).dot(side)
			var sb := (b - o).dot(side)
			var va := (a - o).dot(ax)
			if va < -2.0 or va > float(g[3]) or absf(sb - sa) < 1e-4:
				continue
			var t0 := clampf((-hw - sa) / (sb - sa), 0.0, 1.0)
			var t1 := clampf((hw - sa) / (sb - sa), 0.0, 1.0)
			var cut := Vector2(minf(t0, t1), maxf(t0, t1))
			if cut.y - cut.x < 1e-4:
				continue
			var next := []
			for k: Vector2 in keep:
				if cut.x > k.x:
					next.append(Vector2(k.x, minf(k.y, cut.x)))
				if cut.y < k.y:
					next.append(Vector2(maxf(k.x, cut.y), k.y))
			keep = next
		for k: Vector2 in keep:
			var full: bool = k.x == 0.0 and k.y == 1.0
			var p0 := a.lerp(b, k.x)
			var p1 := a.lerp(b, k.y)
			if p0.distance_to(p1) < 0.05:
				continue
			var mid := (p0 + p1) * 0.5
			var cs := CollisionShape3D.new()
			var box := BoxShape3D.new()
			# full segments overlap their neighbours a little so corners have no gaps
			box.size = Vector3(p0.distance_to(p1) + (0.6 if full else 0.0), WALL_HEIGHT, 0.6)
			cs.shape = box
			var y := map.height_at(mid.x, mid.y)
			cs.position = Vector3(mid.x, y + WALL_HEIGHT * 0.5 - 4.0, mid.y)
			cs.rotation.y = -atan2(p1.y - p0.y, p1.x - p0.x)
			body.add_child(cs)
	return body
