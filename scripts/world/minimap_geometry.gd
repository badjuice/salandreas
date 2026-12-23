class_name MinimapGeometry
extends RefCounted
## Flat, unshaded copy of the map (ground, green areas, roads, buildings) drawn only on
## render layer 20. The minimap's top-down camera sees only this layer; the main camera
## excludes it.

const LAYER := 1 << 19          # render layer 20
const BASE_Y := 400.0           # high above the world so it never shows up in physics or views

# GTA San Andreas radar palette: muted olive-grey land, pale grey roads, blue-grey water,
# darker blocks for buildings, dull greens for parks. Landmarks aren't coloured on the radar;
# they get blips instead.
const COLORS := {
	"ground": Color(0.47, 0.48, 0.38),
	"sea": Color(0.33, 0.45, 0.58),
	"beach": Color(0.69, 0.64, 0.48),
	"quay": Color(0.58, 0.58, 0.55),
	"jetty": Color(0.48, 0.42, 0.32),
	"green": Color(0.33, 0.44, 0.27),
	"sidewalk": Color(0.62, 0.62, 0.58),
	"road": Color(0.80, 0.80, 0.77),
	"parking": Color(0.72, 0.72, 0.70),
	"path": Color(0.63, 0.61, 0.52),
	"building": Color(0.36, 0.37, 0.31),
	"plaza": Color(0.58, 0.58, 0.52),
	"stadium": Color(0.52, 0.50, 0.43),
	"pitch": Color(0.34, 0.49, 0.29),
	"pool": Color(0.40, 0.56, 0.70),
	"rock": Color(0.45, 0.40, 0.33),
	"bridge": Color(0.80, 0.80, 0.77),
	"wall": Color(0.20, 0.20, 0.18),
	"gym": Color(0.53, 0.53, 0.47),
	"zoo": Color(0.53, 0.53, 0.47),
	"museum": Color(0.53, 0.53, 0.47),
	"range": Color(0.53, 0.53, 0.47),
	"apron": Color(0.66, 0.66, 0.62),
	"taxiway": Color(0.60, 0.60, 0.57),
	"runway": Color(0.40, 0.40, 0.40),
	"runway_mark": Color(0.92, 0.92, 0.90),
}


static func build(map: MapData) -> Node3D:
	var root := Node3D.new()
	root.name = "MinimapGeometry"
	var mats := {}
	for k in COLORS:
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = COLORS[k]
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		mats[k] = m
	var mb := MeshBuilder.new()
	# ground
	var o := map.origin
	var e := map.origin + map.size
	if map.base != null:
		# the whole island: its picture (hillshade, sea by depth, OSM roads) under everything,
		# the core's land drawn over it in the map's own ground colour
		# the whole island as one picture (hillshade, sea, roads); the core's streets, blocks
		# and landmarks are drawn over it
		root.add_child(_island_picture(map))
	elif map.coast_loop.is_empty():
		_flat_quad(mb, mats.ground, Vector2(o.x - 500, o.y - 500), Vector2(e.x + 500, e.y + 500), 0.0)
	else:
		_flat_quad(mb, mats.sea, Vector2(o.x - 2000, o.y - 2000), Vector2(e.x + 2000, e.y + 2000), 0.0)
		_flat_poly(mb, mats.beach, map.coast_polygon("shore"), 0.03)
		_flat_poly(mb, mats.ground, map.coast_polygon("beach"), 0.06)
		if not map.port.is_empty():
			var apron := PackedVector2Array(map.port.inner)
			var quay: PackedVector2Array = map.port.quay
			for i in range(quay.size() - 1, -1, -1):
				apron.append(quay[i])
			_flat_poly(mb, mats.quay, apron, 0.08)
			for ju in PortBuilder.JETTIES:
				var p0: Vector2 = map.port.quay_mid + map.port.tangent * ju
				_flat_line(mb, mats.jetty, PackedVector2Array([p0, p0 + map.port.normal * PortBuilder.JETTY_LEN]),
					PortBuilder.DECK_W * 1.5, 0.09)
	# development islets: sand rim, plateau tinted by what's on it, bridges on top
	for isl in map.islands:
		_flat_poly(mb, mats.beach, isl.outline, 0.03)
		var plateau := PackedVector2Array()
		for k in 48:
			var t := TAU * k / 48.0
			plateau.append(isl.center + Vector2(cos(t) * isl.radii.x, sin(t) * isl.radii.y) * isl.plateau_rel)
		_flat_poly(mb, mats[isl.kind] if mats.has(isl.kind) else mats.ground, plateau, 0.06)
	for br in map.bridges:
		_flat_line(mb, mats.bridge, PackedVector2Array([Vector2(br.a.x, br.a.z), Vector2(br.b.x, br.b.z)]),
			br.width + 1.0, 0.35)
	for poly in map.green_areas:
		_flat_poly(mb, mats.green, poly, 0.1)
	for a in map.areas:
		var k: String = a.kind
		if COLORS.has(k):
			_flat_poly(mb, mats[k], a.polygon, 0.12 if k in ["plaza", "stadium"] else 0.15)
	# the airport: apron, taxiways, the dark runway with its dashed centre line and end bars
	var ap := map.airport
	if not ap.is_empty():
		for a in ap.aprons:
			_flat_poly(mb, mats.apron, a, 0.16)
		for t in ap.taxiways:
			_flat_line(mb, mats.taxiway, t.line, t.width, 0.17)
		for r in ap.runways:
			var line: PackedVector2Array = r.line
			_flat_line(mb, mats.runway, line, r.width, 0.18)
			for i in line.size() - 1:
				var a := line[i]
				var b := line[i + 1]
				var d := (b - a).normalized()
				var s := 80.0
				while s + 40.0 < a.distance_to(b) - 80.0:
					_flat_line(mb, mats.runway_mark, PackedVector2Array([a + d * s, a + d * (s + 40.0)]), 3.0, 0.19)
					s += 80.0
			for end in 2:
				var p0: Vector2 = line[0] if end == 0 else line[-1]
				var into: Vector2 = ((line[1] - line[0]) if end == 0 else (line[-2] - line[-1])).normalized()
				_flat_line(mb, mats.runway_mark, PackedVector2Array([p0 + into * 8.0, p0 + into * 38.0]), r.width * 0.85, 0.19)
	for road in map.roads:
		var line := PackedVector2Array()
		for p in road.points:
			line.append(Vector2(p.x, p.z))
		var w: float = road.width
		if road.sidewalk:
			_flat_line(mb, mats.sidewalk, line, w + 2.0 * road.sidewalk_width, 0.2)
		_flat_line(mb, mats.path if road["class"] == "path" else mats.road, line, w, 0.3)
	for b in map.buildings:
		_flat_poly(mb, mats[b.kind] if mats.has(b.kind) else mats.building, b.footprint, 0.4)
	for w in map.alley_walls:
		_flat_line(mb, mats.wall, PackedVector2Array([w.a, w.b]), 0.8, 0.42)
	var mi := MeshInstance3D.new()
	mi.name = "Flat"
	mi.mesh = mb.commit()
	mi.layers = LAYER
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	root.add_child(mi)
	return root


static func _v(p: Vector2, dy: float) -> Vector3:
	return Vector3(p.x, BASE_Y + dy, p.y)


static func _island_picture(map: MapData) -> MeshInstance3D:
	var r := map.world_rect()
	var mi := MeshInstance3D.new()
	mi.name = "IslandPicture"
	var pm := PlaneMesh.new()
	pm.size = r.size
	mi.mesh = pm
	mi.position = Vector3(r.get_center().x, BASE_Y - 0.02, r.get_center().y)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_texture = load(map.island_map_path)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	mi.material_override = m
	mi.layers = LAYER
	return mi


static func _flat_quad(mb: MeshBuilder, mat: Material, a: Vector2, b: Vector2, dy: float) -> void:
	mb.add_quad(mat, _v(a, dy), _v(Vector2(b.x, a.y), dy), _v(b, dy), _v(Vector2(a.x, b.y), dy), Vector3.UP)


static func _flat_poly(mb: MeshBuilder, mat: Material, poly: PackedVector2Array, dy: float) -> void:
	var tri := Geometry2D.triangulate_polygon(poly)
	if tri.is_empty() and poly.size() >= 3:
		# self-intersecting outline (the coast crosses itself at a few cliffs): union it with
		# itself to get clean outlines, then fill the outer ones
		for part in Geometry2D.merge_polygons(poly, poly):
			var t2 := Geometry2D.triangulate_polygon(part)
			if not t2.is_empty() and not Geometry2D.is_polygon_clockwise(part):
				for k in range(0, t2.size(), 3):
					mb.add_tri(mat, _v(part[t2[k]], dy), _v(part[t2[k + 1]], dy), _v(part[t2[k + 2]], dy), Vector3.UP)
		return
	for k in range(0, tri.size(), 3):
		mb.add_tri(mat, _v(poly[tri[k]], dy), _v(poly[tri[k + 1]], dy), _v(poly[tri[k + 2]], dy), Vector3.UP)


static func _flat_line(mb: MeshBuilder, mat: Material, line: PackedVector2Array, width: float, dy: float) -> void:
	var hw := width * 0.5
	for i in line.size() - 1:
		var a := line[i]
		var b := line[i + 1]
		var d := (b - a).normalized()
		var n := Vector2(-d.y, d.x) * hw
		mb.add_quad(mat, _v(a + n, dy), _v(b + n, dy), _v(b - n, dy), _v(a - n, dy), Vector3.UP)
	# round joints/caps
	for p in line:
		const SEG := 10
		for s in SEG:
			var a0 := TAU * s / SEG
			var a1 := TAU * (s + 1) / SEG
			mb.add_tri(mat, _v(p, dy), _v(p + Vector2(cos(a0), sin(a0)) * hw, dy),
				_v(p + Vector2(cos(a1), sin(a1)) * hw, dy), Vector3.UP)
