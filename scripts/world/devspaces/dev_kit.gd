class_name DevKit
extends RefCounted
## Shared pieces for the gym, zoo and museum islands: labels, plaques, plinths, metric
## floors, scale references and teleport pads.

const LABEL_RANGE := 70.0


static func label(parent: Node, pos: Vector3, text: String, font_size := 64, pixel := 0.008,
		yaw := 0.0, billboard := false, color := Color.WHITE, width := 0.0) -> GeometryInstance3D:
	if width > 0.0:
		return _flat_label(parent, pos, text, font_size, pixel, yaw, color, width)
	return text3d(parent, pos, text, font_size, pixel, yaw, billboard, color)


## Extruded 3D letters (TextMesh): same size as a Label3D with this font size and pixel size,
## with depth, shading and a shadow. Billboard ones turn to face the camera around Y.
static var _text_mats := {}

static func text3d(parent: Node, pos: Vector3, text: String, font_size := 64, pixel := 0.008,
		yaw := 0.0, billboard := false, color := Color.WHITE) -> MeshInstance3D:
	var tm := TextMesh.new()
	tm.text = text
	tm.font_size = font_size
	tm.pixel_size = pixel
	tm.depth = font_size * pixel * 0.2           # letters 1/5 as deep as they are tall
	tm.curve_step = 2.0                          # coarser outlines: fewer triangles
	tm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tm.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	# white flat labels relied on a black outline; solid letters read better dark on the
	# light floors and coloured blocks
	if color == Color.WHITE:
		color = Color(0.12, 0.12, 0.14)
	var key := "%s|%s" % [color.to_html(), billboard]
	if not _text_mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.roughness = 0.45
		m.metallic = 0.1
		if billboard:
			m.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
			m.billboard_keep_scale = true
		_text_mats[key] = m
	tm.material = _text_mats[key]
	var mi := MeshInstance3D.new()
	mi.name = "Text3D"
	mi.mesh = tm
	mi.position = pos
	mi.rotation.y = yaw
	mi.visibility_range_end = LABEL_RANGE
	mi.visibility_range_end_margin = 5.0
	parent.add_child(mi)
	return mi


## Flat text that wraps at `width` metres (long text printed on boards).
static func _flat_label(parent: Node, pos: Vector3, text: String, font_size: int, pixel: float,
		yaw: float, color: Color, width: float) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = font_size
	l.pixel_size = pixel
	l.outline_size = 3
	l.outline_modulate = Color(0, 0, 0, 0.85)
	l.modulate = color
	l.position = pos
	l.rotation.y = yaw
	l.double_sided = false
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.width = width / pixel
	l.visibility_range_end = LABEL_RANGE
	l.visibility_range_end_margin = 5.0
	parent.add_child(l)
	return l


## Yaw for a node whose front (+Z, as Label3D reads) faces `dir`.
static func yaw_facing(dir: Vector2) -> float:
	return atan2(dir.x, dir.y)


## Information board on two posts: title and body text, front facing `face`.
static func plaque(mb: MeshBuilder, parent: Node, mats: Dictionary, ground: Vector3, face: Vector2,
		title: String, body: String, width := 3.2, height := 2.0) -> void:
	face = face.normalized()
	var right := Vector2(face.y, -face.x)
	var yaw := yaw_facing(face)
	var sign := {"title": title, "mb": mb, "ground": ground, "right": Vector3(right.x, 0, right.y),
		"face": Vector3(face.x, 0, face.y), "width": width, "height": height, "ranges": {}, "nodes": []}
	for m: Material in [mats.metal, mats.dev_panel]:
		sign.ranges[m] = [mb._surf(m).v.size(), 0]
	for s: float in [-1.0, 1.0]:
		var p := Vector2(ground.x, ground.z) + right * (width * 0.5 - 0.15) * s
		LandmarkBuilder._box(mb, mats.metal, Vector3(p.x, ground.y, p.y), Vector3(0.08, 0.9 + height, 0.08), right, false)
	var c := Vector3(ground.x, ground.y + 0.9, ground.z)
	LandmarkBuilder._box(mb, mats.dev_panel, c, Vector3(width, height, 0.06), right, true)
	var front := Vector3(face.x, 0, face.y) * 0.04
	# raised 3D title and caption, each shrunk to fit between the posts
	var room_w := width - 0.7
	sign.nodes.append(text3d(parent, c + front + Vector3(0, height * 0.68, 0), title, 48, _fit(title, 48, 0.006, room_w), yaw, false, Color(1.0, 0.85, 0.35)))
	if body != "":
		sign.nodes.append(text3d(parent, c + front + Vector3(0, height * 0.3, 0), body, 32, _fit(body, 32, 0.0055, room_w), yaw, false, Color(0.92, 0.92, 0.92)))
	for m: Material in sign.ranges:
		sign.ranges[m][1] = mb._surf(m).v.size()
	signs.append(sign)


## Pixel size for `text` at `font_size`: `px`, or smaller so it is at most `room` metres wide.
static func _fit(text: String, font_size: int, px: float, room: float) -> float:
	var w := ThemeDB.fallback_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x * px
	return px * room / w if w > room else px


static func plinth(mb: MeshBuilder, mats: Dictionary, ground: Vector3, size: Vector2, h := 0.3) -> Vector3:
	LandmarkBuilder._box(mb, mats.dev_plinth, ground - Vector3(0, 0.1, 0), Vector3(size.x, h + 0.1, size.y), Vector2.RIGHT, true)
	return ground + Vector3(0, h, 0)


## Metric floor slab (grid shader) on a flat plateau.
static func floor_slab(mb: MeshBuilder, mats: Dictionary, center: Vector2, half: Vector2, y: float) -> void:
	var a := Vector3(center.x - half.x, y, center.y - half.y)
	var b := Vector3(center.x + half.x, y, center.y - half.y)
	var c := Vector3(center.x + half.x, y, center.y + half.y)
	var d := Vector3(center.x - half.x, y, center.y + half.y)
	mb.add_quad(mats.dev_grid, a, b, c, d, Vector3.UP)
	# a curb so the slab edge reads
	for e in [[a, b], [b, c], [c, d], [d, a]]:
		var p: Vector3 = e[0]
		var q: Vector3 = e[1]
		AntennaBuilder.beam(mb, mats.dev_grey, p + Vector3(0, 0.04, 0), q + Vector3(0, 0.04, 0), 0.12)


## 1.8 m figure + a 1 m cube: scale reference next to exhibits.
static func scale_ref(mb: MeshBuilder, parent: Node, mats: Dictionary, ground: Vector3, with_cube := true) -> void:
	LandmarkBuilder._prism(mb, mats.dev_figure, ground, 0.17, 0.17, 0.85, 8, 0.0, false)          # legs
	LandmarkBuilder._prism(mb, mats.dev_figure, ground + Vector3(0, 0.85, 0), 0.2, 0.17, 0.65, 8, 0.0, false)  # torso
	LandmarkBuilder._prism(mb, mats.dev_figure, ground + Vector3(0, 1.52, 0), 0.11, 0.11, 0.28, 8, 0.0, false)  # head
	label(parent, ground + Vector3(0, 2.0, 0), "1.80 m", 40, 0.006, 0.0, true)
	if with_cube:
		var c := ground + Vector3(0.9, 0, 0)
		LandmarkBuilder._box(mb, mats.dev_orange, c, Vector3(1, 1, 1), Vector2.RIGHT, true)
		label(parent, c + Vector3(0, 1.25, 0), "1 m", 40, 0.006, 0.0, true)


static func pad(mb: MeshBuilder, parent: Node, mats: Dictionary, ground: Vector3, target: Vector3,
		target_yaw: float, dest: String) -> void:
	var col := TeleportPad.color_of(dest)
	LandmarkBuilder._prism(mb, mats.dev_pad, ground - Vector3(0, 0.05, 0), 1.0, 0.9, 0.15, 16, 0.0, false)
	LandmarkBuilder._prism(mb, _glow(col), ground + Vector3(0, 0.1, 0), 0.6, 0.6, 0.02, 16, 0.0, false)
	var area := TeleportPad.new()
	area.name = "Pad_" + dest.validate_node_name()
	area.position = ground + Vector3(0, 0.6, 0)
	area.target = target
	area.target_yaw = target_yaw
	area.dest = dest
	area.collision_layer = 0
	area.collision_mask = 2       # the player
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 0.8
	cyl.height = 1.4
	cs.shape = cyl
	area.add_child(cs)
	parent.add_child(area)
	# a soft column of light in the destination's colour, seen from afar
	var beam := MeshInstance3D.new()
	beam.name = "Beam_" + dest.validate_node_name()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.55
	cm.bottom_radius = 0.62
	cm.height = 2.6
	cm.cap_top = false
	cm.cap_bottom = false
	cm.radial_segments = 20
	var bm := StandardMaterial3D.new()
	bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	bm.cull_mode = BaseMaterial3D.CULL_DISABLED
	bm.albedo_color = Color(col, 0.22)
	bm.disable_fog = true
	cm.material = bm
	beam.mesh = cm
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beam.position = ground + Vector3(0, 1.4, 0)
	beam.visibility_range_end = 250.0
	parent.add_child(beam)
	label(parent, ground + Vector3(0, 3.0, 0), "→ " + TeleportPad.NAMES.get(dest, dest.to_upper()), 56, 0.008, 0.0, true, col.lightened(0.25))


static var _ladder_mats := {}


## Ladder paint (yellow) or bare galvanised steel (rungs and brackets).
static func ladder_material(bare := false) -> Material:
	if not _ladder_mats.has(bare):
		var m := StandardMaterial3D.new()
		if bare:
			m.albedo_color = Color(0.78, 0.8, 0.82)
			m.metallic = 0.85
			m.roughness = 0.32
		else:
			m.albedo_color = Color(0.98, 0.76, 0.08)
			m.metallic = 0.35
			m.roughness = 0.45
		_ladder_mats[bare] = m
	return _ladder_mats[bare]


static var _glows := {}


static func _glow(col: Color) -> Material:
	var key := col.to_html()
	if not _glows.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = col
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = 1.6
		_glows[key] = m
	return _glows[key]


## A ladder against a wall: rails and rungs (visual) + a node in the "ladder" group the player
## climbs (see Player._ladder_in_reach). bottom: foot of the ladder on the ground, normal: out
## of the wall, top_y: height of the top of the wall.
static func ladder(mb: MeshBuilder, parent: Node, mats: Dictionary, bottom: Vector3, normal: Vector3, top_y: float) -> void:
	# painted safety-yellow steel with galvanised rungs: stands out from any wall
	var side := normal.cross(Vector3.UP).normalized() * 0.25
	var off := normal * 0.16
	var paint := ladder_material()
	var steel := ladder_material(true)
	for s: float in [-1.0, 1.0]:
		AntennaBuilder.beam(mb, paint, bottom + off + side * s, Vector3(bottom.x, top_y + 1.0, bottom.z) + off + side * s, 0.06)
		# brackets holding it off the wall, bottom and top
		for by: float in [bottom.y + 0.5, top_y - 0.3]:
			var b0 := Vector3(bottom.x, by, bottom.z) + side * s
			AntennaBuilder.beam(mb, steel, b0, b0 + off, 0.035)
	var y := bottom.y + 0.3
	while y < top_y + 0.9:
		AntennaBuilder.beam(mb, steel, Vector3(bottom.x, y, bottom.z) + off - side, Vector3(bottom.x, y, bottom.z) + off + side, 0.035)
		y += 0.3
	var n := Node3D.new()
	n.name = "Ladder"
	n.position = bottom
	n.set_meta("bottom", bottom)
	n.set_meta("top", Vector3(bottom.x, top_y, bottom.z))
	n.set_meta("normal", normal)
	n.add_to_group("ladder", true)
	parent.add_child(n)


# ------------------------------------------------------------ sign clearance --

## Every plaque built so far (see check_signs).
static var signs := []
## "title: what it hits" for every clash found by check_signs, for the tests.
static var clashes := PackedStringArray()

const SIGN_SIDE := 0.15     # clearance beside the posts (m)
const SIGN_DEPTH := 0.35    # clearance in front of and behind the board (m)
const SIGN_VIEW := 3.0      # nothing between the board face and a reader this close (m)


## Checks that nothing built into `mb` or under `root` reaches into the space of a plaque:
## the board, its posts and a margin around them, from just above the floor to above the top.
## Prints each clash and returns how many it found.
static func check_signs(mb: MeshBuilder, root: Node3D, where: String) -> int:
	var found := 0
	for sg in signs:
		if sg.mb != mb:
			continue
		var r: Vector3 = sg.right
		var f: Vector3 = sg.face
		var top: float = 0.9 + sg.height + 0.1
		var hits := {}
		# 1: the sign itself plus a margin; 2: the line of sight in front of the board face
		var body_half := Vector3(sg.width * 0.5 + SIGN_SIDE, (top - 0.15) * 0.5, SIGN_DEPTH)
		var view_half := Vector3(sg.width * 0.5 - 0.3, sg.height * 0.5 - 0.1, (SIGN_VIEW - SIGN_DEPTH) * 0.5)
		for zone in [[body_half, sg.ground + Vector3(0, 0.15 + body_half.y, 0), "inside the sign"],
				[view_half, sg.ground + Vector3(0, 0.9 + sg.height * 0.5, 0) + f * (SIGN_DEPTH + view_half.z), "blocks the view"]]:
			var half: Vector3 = zone[0]
			var centre: Vector3 = zone[1]
			var what: String = zone[2]
			var to_local := func(p: Vector3) -> Vector3:
				var d := p - centre
				return Vector3(d.dot(r), d.y, d.dot(f))
			var reach := half.length()
			# triangles of the merged island mesh, except the plaque's own
			for m: Material in mb._surfaces:
				var v: PackedVector3Array = mb._surfaces[m].v
				var skip: Array = sg.ranges.get(m, [0, 0])
				for i in range(0, v.size(), 3):
					if i >= skip[0] and i < skip[1]:
						continue
					var a := v[i]
					var b := v[i + 1]
					var c := v[i + 2]
					if minf(a.distance_to(centre), minf(b.distance_to(centre), c.distance_to(centre))) > reach + a.distance_to(b) + b.distance_to(c):
						continue
					if _tri_box(to_local.call(a), to_local.call(b), to_local.call(c), half):
						hits[what + ": mesh " + (m.resource_path.get_file().get_basename() if m.resource_path != "" else str(m))] = true
			# separate nodes: exhibits, labels, other text
			for n in _descendants(root):
				if n in sg.nodes or not (n is GeometryInstance3D):
					continue
				var box := _node_aabb(n)
				if box.size == Vector3.ZERO:
					continue
				var xf := _global(n, root)
				var lo := Vector3(INF, INF, INF)
				var hi := -lo
				for k in 8:
					var p: Vector3 = to_local.call(xf * box.get_endpoint(k))
					lo = lo.min(p)
					hi = hi.max(p)
				if lo.x < half.x and hi.x > -half.x and lo.y < half.y and hi.y > -half.y and lo.z < half.z and hi.z > -half.z:
					hits[what + ": %s %s" % [n.get_class(), n.name if not (n is Label3D) else '"%s"' % (n as Label3D).text.left(24)]] = true
		for h in hits:
			var msg := "%s / %s: %s" % [where, sg.title, h]
			print("[signs] CLASH ", msg)
			clashes.append(msg)
			found += 1
	print("[signs] %s: %d signs checked, %d clashes" % [where, signs.filter(func(x): return x.mb == mb).size(), found])
	return found


static func _descendants(n: Node) -> Array:
	var out := []
	for c in n.get_children():
		out.append(c)
		out.append_array(_descendants(c))
	return out


## Global transform of a node that is not in the tree yet (chain of local transforms to root).
static func _global(n: Node, root: Node) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur := n
	while cur != null and cur != root:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	if root is Node3D:
		xf = (root as Node3D).transform * xf
	return xf


static func _node_aabb(n: GeometryInstance3D) -> AABB:
	if n is MeshInstance3D:
		var mesh := (n as MeshInstance3D).mesh
		if mesh is TextMesh:
			# billboard text turns: use a box as wide as the text all round
			var a := mesh.get_aabb()
			if (mesh.material as BaseMaterial3D) and (mesh.material as BaseMaterial3D).billboard_mode != BaseMaterial3D.BILLBOARD_DISABLED:
				var w := maxf(a.size.x, a.size.z) * 0.5
				return AABB(Vector3(-w, a.position.y, -w), Vector3(2 * w, a.size.y, 2 * w))
			return a
		return mesh.get_aabb() if mesh else AABB()
	if n is MultiMeshInstance3D:
		var mm := (n as MultiMeshInstance3D).multimesh
		if mm == null or mm.mesh == null or mm.instance_count == 0:
			return AABB()
		var ma := mm.mesh.get_aabb()
		var out := AABB()
		for i in mm.instance_count:
			var t := mm.get_instance_transform(i) * ma
			out = t if i == 0 else out.merge(t)
		return out.grow(1.0)     # fish swim around their spot
	if n is Label3D:
		var l := n as Label3D
		var sz := ThemeDB.fallback_font.get_multiline_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT,
			l.width if l.autowrap_mode != TextServer.AUTOWRAP_OFF else -1.0, l.font_size) * l.pixel_size
		var x0 := 0.0 if l.horizontal_alignment == HORIZONTAL_ALIGNMENT_LEFT else -sz.x * 0.5
		var depth := sz.x if l.billboard != BaseMaterial3D.BILLBOARD_DISABLED else 0.05
		return AABB(Vector3(x0, -sz.y * 0.5, -depth * 0.5), Vector3(sz.x, sz.y, depth))
	return n.get_aabb()


## Triangle (in box space) against a box of half size h centred on the origin
## (separating axis test, Akenine-Moller).
static func _tri_box(a: Vector3, b: Vector3, c: Vector3, h: Vector3) -> bool:
	var lo := a.min(b).min(c)
	var hi := a.max(b).max(c)
	if lo.x > h.x or hi.x < -h.x or lo.y > h.y or hi.y < -h.y or lo.z > h.z or hi.z < -h.z:
		return false
	var e := [b - a, c - b, a - c]
	var n: Vector3 = e[0].cross(e[1])
	if absf(n.dot(a)) > h.x * absf(n.x) + h.y * absf(n.y) + h.z * absf(n.z):
		return false
	for ei: Vector3 in e:
		for ax: Vector3 in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
			var axis := ax.cross(ei)
			if axis.length_squared() < 1e-12:
				continue
			var pa := a.dot(axis)
			var pb := b.dot(axis)
			var pc := c.dot(axis)
			var rad := h.x * absf(axis.x) + h.y * absf(axis.y) + h.z * absf(axis.z)
			if minf(pa, minf(pb, pc)) > rad or maxf(pa, maxf(pb, pc)) < -rad:
				return false
	return true
