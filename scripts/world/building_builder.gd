class_name BuildingBuilder
extends RefCounted
## Extrudes building footprints into boxes with flat roofs, merged per chunk, with trimesh
## collision per chunk. Houses get their own storey count and parapet height, some a recessed
## top floor, and roof clutter (water tanks, stair huts, rebar of an unfinished floor), which
## sits in a separate mesh that fades out at ROOF_DETAIL_RANGE.
## Culling: every chunk also gets an occluder made of its walls, so the renderer skips what
## is hidden behind the houses (rendering/occlusion_culling/use_occlusion_culling).

const CHUNK := 64.0
const SINK := 0.5          # walls start this far below the lowest ground under the footprint
const WALL_TILE := 3.0     # metres per texture repeat on walls (one storey / one window)
const PARAPET := 0.4       # default when the converter gave none
const ROOF_DETAIL_RANGE := 220.0
const OCCLUDER_MIN_HEIGHT := 2.5
const BAND_H := 1.0        # plinth band along the bottom of the walls (above the ground)

## Wall palettes of the grid texture pack (tools/make_textures.py), grouped by how tall the
## house is: low ones in the warm earth colours, the taller ones in the cooler colours. Within
## a group the neighbourhood picks the colours, so a district has its own look.
const PALETTES := ["teal", "mint", "orange", "terracotta", "sand", "cream", "lavender", "sky", "ochre", "rose"]
const BY_HEIGHT := [
	["sand", "cream", "terracotta", "ochre", "rose"],      # one storey
	["orange", "mint", "sky", "cream", "terracotta", "rose"],   # two
	["teal", "lavender", "sky", "mint", "orange"],         # three and up
]


static func palette_for(map: MapData, b: Dictionary) -> String:
	var h: float = b.height
	var group: Array = BY_HEIGHT[0 if h < 4.5 else (1 if h < 7.5 else 2)]
	var d := map.district_at(b.center) if map.has_method("district_at") else -1
	var k := (maxi(d, 0) * 3 + absi(hash(b.id * 7919)) % 3) % group.size()
	return group[k]


## kind_walls: building kind (police, hospital, church...) -> wall material, overriding the
## random pick. Extras for landmark buildings (signs, towers...) come from LandmarkBuilder.
static func build(map: MapData, wall_mats: Array, roof_mat: Material, kind_walls := {}, mats := {}) -> Node3D:
	var root := Node3D.new()
	root.name = "Buildings"
	var chunks := {}
	var details := {}
	var occ := {}
	for b in map.buildings:
		var key := Vector2i(floori(b.center.x / CHUNK), floori(b.center.y / CHUNK))
		if not chunks.has(key):
			chunks[key] = MeshBuilder.new()
			chunks[key].planar_uv = {roof_mat: true}
			details[key] = MeshBuilder.new()
			occ[key] = [PackedVector3Array(), PackedInt32Array()]
		var wall: Material = wall_mats[absi(hash(b.id * 7919)) % wall_mats.size()]
		var band: Material = null
		if mats.has("wall_by"):
			var pal := palette_for(map, b)
			wall = mats.wall_by[pal]
			band = mats.band_by[pal]
		if kind_walls.has(b.kind):
			wall = kind_walls[b.kind]
		_building(chunks[key], b, wall, roof_mat, occ[key], band, map)
		if not b.roof.is_empty() and not mats.is_empty():
			_roof_details(details[key], b, wall, mats)
	for key in chunks:
		var mb: MeshBuilder = chunks[key]
		var mi := MeshInstance3D.new()
		mi.name = "Buildings_%d_%d" % [key.x, key.y]
		mi.mesh = mb.commit()
		root.add_child(mi)
		var body := mb.make_collision_body("Collision_%d_%d" % [key.x, key.y])
		root.add_child(body)
		var dm: MeshBuilder = details[key]
		if not dm.is_empty():
			var di := MeshInstance3D.new()
			di.name = "RoofDetails_%d_%d" % [key.x, key.y]
			di.mesh = dm.commit()
			di.visibility_range_end = ROOF_DETAIL_RANGE
			di.visibility_range_end_margin = 20.0
			di.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			root.add_child(di)
			var db := dm.make_collision_body("RoofCollision_%d_%d" % [key.x, key.y])
			if db:
				root.add_child(db)
		if not occ[key][0].is_empty():
			var oc := ArrayOccluder3D.new()
			oc.set_arrays(occ[key][0], occ[key][1])
			var oi := OccluderInstance3D.new()
			oi.name = "Occluder_%d_%d" % [key.x, key.y]
			oi.occluder = oc
			root.add_child(oi)
	return root


static func _signed_area(fp: PackedVector2Array) -> float:
	var a := 0.0
	for i in fp.size():
		var p := fp[i]
		var q := fp[(i + 1) % fp.size()]
		a += p.x * q.y - q.x * p.y
	return a * 0.5


static func _building(mb: MeshBuilder, b: Dictionary, wall: Material, roof: Material, occ: Array,
		band: Material = null, map: MapData = null) -> void:
	var foot := float(b.base)
	var fp: PackedVector2Array = b.footprint
	var y0: float = b.base - SINK
	var y1: float = b.top_ground + b.height
	var parapet: float = b.parapet if b.storeys > 0 else PARAPET
	if b.has("upper"):
		# recessed top floor: the main block stops one storey lower, with a roof terrace
		var y_low: float = y1 - b.upper_height
		_prism(mb, fp, y0, y_low, parapet, wall, roof, occ, band, foot + BAND_H, foot, map)
		_prism(mb, b.upper, y_low, y1, 0.25, wall, roof, [], null, -INF, foot)
	else:
		_prism(mb, fp, y0, y1, parapet, wall, roof, occ, band, foot + BAND_H, foot, map)


## Walls from y0 to y1 around fp, a parapet of height `parapet` and a flat roof at y1.
## occ: [vertices, indices] of the chunk occluder (or empty to skip).
## The texture starts at the bottom-left corner of every wall: a whole tile sits on `foot` (the
## ground floor level, default y0), so tiles are never cut at the bottom (only at the top and
## the right end), and windows line up storey by storey on every wall of the building.
static func _prism(mb: MeshBuilder, fp: PackedVector2Array, y0: float, y1: float, parapet: float,
		wall: Material, roof: Material, occ: Array, band: Material = null, band_top := -INF, foot := NAN,
		map: MapData = null) -> void:
	var ccw := _signed_area(fp) > 0.0
	if is_nan(foot):
		foot = y0
	var foot0 := foot
	var band_h := band_top - foot0
	var oy0 := y0 + SINK + 0.3
	var oy1 := y1 - 0.2
	var occ_ok := not occ.is_empty() and oy1 - oy0 > OCCLUDER_MIN_HEIGHT
	for i in fp.size():
		var a := fp[i]
		var c := fp[(i + 1) % fp.size()]
		var len := a.distance_to(c)
		if len < 0.01:
			continue
		var d := (c - a) / len
		var n2 := Vector2(d.y, -d.x) if ccw else Vector2(-d.y, d.x)
		var n := Vector3(n2.x, 0, n2.y)
		# with the map: each wall starts at the lowest ground in front of it, so its bottom
		# row of squares is whole where it meets the ground (slopes: the low end)
		if map != null:
			foot = INF
			for k in 5:
				var g := a.lerp(c, k / 4.0) + n2 * 0.4
				foot = minf(foot, map.height_at(g.x, g.y))
			foot = clampf(foot, y0 + 0.05, foot0 + 2.0)
			band_top = foot + band_h
		# texture v grows downwards: v = 0 (a tile's bottom edge) at the foot, negative going up
		var vy := func(y: float) -> float: return -(y - foot) / WALL_TILE
		# texture u = 0 at the left end seen from outside (c), growing to the right (a)
		var u := -len / WALL_TILE      # so a gets texture u = len / WALL_TILE, c gets 0
		var u1 := 0.0
		var v_top: float = vy.call(y1)
		var v_bot: float = vy.call(y0)
		# u runs against the edge direction so textures read correctly from outside
		if band != null and band_top > y0 and band_top < y1 - 1.0:
			# the plinth band from the foot of the wall up to band_top, the wall above it
			var v_b: float = vy.call(band_top)
			mb.add_quad(wall,
				Vector3(a.x, y1, a.y), Vector3(c.x, y1, c.y), Vector3(c.x, band_top, c.y), Vector3(a.x, band_top, a.y), n,
				Vector2(-u, v_top), Vector2(-u1, v_top), Vector2(-u1, v_b), Vector2(-u, v_b), true)
			mb.add_quad(band,
				Vector3(a.x, band_top, a.y), Vector3(c.x, band_top, c.y), Vector3(c.x, y0, c.y), Vector3(a.x, y0, a.y), n,
				Vector2(-u, v_b), Vector2(-u1, v_b), Vector2(-u1, v_bot), Vector2(-u, v_bot), true)
		else:
			mb.add_quad(wall,
				Vector3(a.x, y1, a.y), Vector3(c.x, y1, c.y), Vector3(c.x, y0, c.y), Vector3(a.x, y0, a.y), n,
				Vector2(-u, v_top), Vector2(-u1, v_top), Vector2(-u1, v_bot), Vector2(-u, v_bot), true)
		if occ_ok and len > 1.5:
			# occluder slightly inside the wall so it never hides the wall itself
			var ai := a - n2 * 0.15
			var ci := c - n2 * 0.15
			var base: int = occ[0].size()
			occ[0].append_array([Vector3(ai.x, oy1, ai.y), Vector3(ci.x, oy1, ci.y), Vector3(ci.x, oy0, ci.y), Vector3(ai.x, oy0, ai.y)])
			occ[1].append_array([base, base + 1, base + 2, base, base + 2, base + 3])
		# parapet around the roof (outer face continues the wall, inner face and top)
		var yp := y1 + parapet
		mb.add_quad(wall,
			Vector3(a.x, yp, a.y), Vector3(c.x, yp, c.y), Vector3(c.x, y1, c.y), Vector3(a.x, y1, a.y), n,
			Vector2(-u, vy.call(yp)), Vector2(-u1, vy.call(yp)), Vector2(-u1, v_top), Vector2(-u, v_top), true)
		var inset := n2 * -0.2
		var ai2 := a + inset
		var ci2 := c + inset
		mb.add_quad(roof,
			Vector3(a.x, yp, a.y), Vector3(c.x, yp, c.y), Vector3(ci2.x, yp, ci2.y), Vector3(ai2.x, yp, ai2.y), Vector3.UP,
			Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, true)
		mb.add_quad(roof,
			Vector3(ai2.x, yp, ai2.y), Vector3(ci2.x, yp, ci2.y), Vector3(ci2.x, y1, ci2.y), Vector3(ai2.x, y1, ai2.y), -n,
			Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, true)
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


## Roof clutter from tools/town.py: water tanks on stands, stair huts, rebar of unfinished floors.
static func _roof_details(mb: MeshBuilder, b: Dictionary, wall: Material, mats: Dictionary) -> void:
	var y_top: float = b.top_ground + b.height
	var y: float = y_top
	for r in b.roof:
		if b.has("upper"):   # clutter sits on the terrace unless it's on the top floor
			var at := Vector2(r.pos[0], r.pos[1]) if r.has("pos") else Vector2(INF, INF)
			y = y_top if Geometry2D.is_point_in_polygon(at, b.upper) else y_top - b.upper_height
		match String(r.type):
			"tank":
				var p := Vector2(r.pos[0], r.pos[1])
				var s: float = r.size
				for k in 4:
					var o := Vector2.from_angle(TAU * k / 4.0 + PI / 4.0) * s * 0.75
					LandmarkBuilder._box(mb, mats.metal, Vector3(p.x + o.x, y, p.y + o.y), Vector3(0.08, 0.5, 0.08), Vector2.RIGHT, false)
				LandmarkBuilder._prism(mb, mats.tank, Vector3(p.x, y + 0.5, p.y), s, s, s * 1.7, 10, 0.0, true)
				LandmarkBuilder._prism(mb, mats.tank, Vector3(p.x, y + 0.5 + s * 1.7, p.y), s, s * 0.35, s * 0.3, 10, 0.0, false)
			"hut":
				var p := Vector2(r.pos[0], r.pos[1])
				var right := Vector2.from_angle(float(r.angle))
				LandmarkBuilder._box(mb, wall, Vector3(p.x, y, p.y), Vector3(2.2, 2.4, 2.2), right, true)
				LandmarkBuilder._box(mb, mats.roof_slab, Vector3(p.x, y + 2.4, p.y), Vector3(2.5, 0.15, 2.5), right, true)
				var fwd := Vector2(-right.y, right.x)
				var dp := p + fwd * 1.11
				LandmarkBuilder._box(mb, mats.shed_door, Vector3(dp.x, y, dp.y), Vector3(0.9, 2.0, 0.04), right, false)
			"rebar":
				for q in r.points:
					var c := Vector2(q[0], q[1])
					var hgt := 0.8 + absf(sin(c.x * 3.1 + c.y * 1.7)) * 0.9
					for k in 4:
						var o := Vector2.from_angle(TAU * k / 4.0 + 0.4) * 0.09
						LandmarkBuilder._box(mb, mats.rebar, Vector3(c.x + o.x, y, c.y + o.y),
							Vector3(0.03, hgt + 0.1 * k, 0.03), Vector2.RIGHT, false)
				# a stub of the next storey's columns at the corners
				for q in r.points:
					LandmarkBuilder._box(mb, wall, Vector3(q[0], y, q[1]), Vector3(0.3, 0.35, 0.3), Vector2.RIGHT, false)
