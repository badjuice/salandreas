class_name SeaBuilder
extends RefCounted
## The sea around the island: a finely subdivided water surface around the map (vertex waves)
## with a flat skirt out to the horizon. The surface is two-sided so it can be seen from below
## when diving. (_wade_wall, the old invisible wall in the water, is kept for reference.)

const GRID_STEP := 5.0          # water vertex spacing near the island (m)
const LAND_CLEAR := 4.0         # water mesh stops where the ground is this far above the sea
const GRID_MARGIN := 60.0       # fine grid reaches this far beyond the heightmap
const COARSE_STEP := 30.0       # the flat water over the rest of the island's sea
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
static func height_texture(map: MapData, g: MapData.Grid = null) -> ImageTexture:
	if g != null:
		var bimg := Image.create_from_data(g.cols, g.rows, false, Image.FORMAT_RF, g.heights.to_byte_array())
		bimg.convert(Image.FORMAT_RH)
		return ImageTexture.create_from_image(bimg)
	var img := Image.create_from_data(map.cols, map.rows, false, Image.FORMAT_RF, map.heights.to_byte_array())
	img.convert(Image.FORMAT_RH)
	return ImageTexture.create_from_image(img)


static func _water_mesh(map: MapData, mat: Material) -> ArrayMesh:
	# the fine grid round the core (its corners on the coarse lattice), the coarse one over the
	# rest of the island's sea (flat: the swell fades out before the fine grid's edge)
	var lo := ((map.origin - Vector2.ONE * GRID_MARGIN) / COARSE_STEP).floor() * COARSE_STEP
	var hi := ((map.origin + map.size + Vector2.ONE * GRID_MARGIN) / COARSE_STEP).ceil() * COARSE_STEP
	var verts := PackedVector3Array()
	var idx := PackedInt32Array()
	_grid(map, lo, hi, GRID_STEP, Rect2(), verts, idx)
	var wr := map.world_rect()
	var wlo := lo
	var whi := hi
	if map.base != null:
		wlo = (wr.position / COARSE_STEP).floor() * COARSE_STEP
		whi = (wr.end / COARSE_STEP).ceil() * COARSE_STEP
		_grid(map, wlo, whi, COARSE_STEP, Rect2(lo, hi - lo), verts, idx)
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
	# skirt: 8 flat quads from the grids' border out to the horizon
	var c := (wlo + whi) * 0.5
	var H := maxf(HORIZON, (whi - wlo).length() * 1.5)
	var xs := [c.x - H, wlo.x, whi.x, c.x + H]
	var zs := [c.y - H, wlo.y, whi.y, c.y + H]
	for j in 3:
		for i in 3:
			if i == 1 and j == 1:
				continue
			var bi := verts.size()
			verts.append(Vector3(xs[i], 0, zs[j]))
			verts.append(Vector3(xs[i + 1], 0, zs[j]))
			verts.append(Vector3(xs[i + 1], 0, zs[j + 1]))
			verts.append(Vector3(xs[i], 0, zs[j + 1]))
			idx.append_array([bi, bi + 1, bi + 2, bi, bi + 2, bi + 3])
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


## Water quads on a grid from lo to hi, skipping the rectangle `hole` and every quad with no wet
## corner: a corner is dry on land well above the sea, or on ground the open sea doesn't reach
## (the Pedra de Lume crater floor lies below the sea level and holds none of it).
static func _grid(map: MapData, lo: Vector2, hi: Vector2, st: float, hole: Rect2, verts: PackedVector3Array,
		idx: PackedInt32Array) -> void:
	var nx := int(round((hi.x - lo.x) / st))
	var nz := int(round((hi.y - lo.y) / st))
	var b0 := verts.size()
	var is_dry := PackedByteArray()
	is_dry.resize((nx + 1) * (nz + 1))
	for r in nz + 1:
		for c in nx + 1:
			var p := lo + Vector2(c, r) * st
			verts.append(Vector3(p.x, 0.0, p.y))
			var dry := map.height_at(p.x, p.y) > map.sea_level + LAND_CLEAR or not map.is_ocean(p)
			if not map.in_world(p) and map.base != null:
				dry = false
			is_dry[r * (nx + 1) + c] = 1 if dry else 0
	var use_hole := hole.size != Vector2.ZERO
	for r in nz:
		for c in nx:
			if use_hole and hole.encloses(Rect2(lo + Vector2(c, r) * st, Vector2(st, st)).grow(-0.01)):
				continue
			var i := r * (nx + 1) + c
			if is_dry[i] and is_dry[i + 1] and is_dry[i + nx + 1] and is_dry[i + nx + 2]:
				continue
			idx.append_array([b0 + i, b0 + i + 1, b0 + i + nx + 2, b0 + i, b0 + i + nx + 2, b0 + i + nx + 1])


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
