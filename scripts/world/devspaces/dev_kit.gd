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
	for s: float in [-1.0, 1.0]:
		var p := Vector2(ground.x, ground.z) + right * (width * 0.5 - 0.15) * s
		LandmarkBuilder._box(mb, mats.metal, Vector3(p.x, ground.y, p.y), Vector3(0.08, 0.9 + height, 0.08), right, false)
	var c := Vector3(ground.x, ground.y + 0.9, ground.z)
	LandmarkBuilder._box(mb, mats.dev_panel, c, Vector3(width, height, 0.06), right, true)
	var front := Vector3(face.x, 0, face.y) * 0.04
	# raised 3D title at the top; the body is printed on the board below it, sized with the
	# real font so the wrapped text fits inside the panel
	var font := ThemeDB.fallback_font
	var title_px := 0.006
	var tw := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 48).x * title_px
	if tw > width - 0.7:
		title_px *= (width - 0.7) / tw
	text3d(parent, c + front + Vector3(0, height - 0.22, 0), title, 48, title_px, yaw, false, Color(1.0, 0.85, 0.35))
	var room_w := width - 0.7         # clear of the two posts, which stand in front of the board
	var room_h := height - 0.6
	var px := 0.0045
	while px > 0.0015:
		var sz := font.get_multiline_string_size(body, HORIZONTAL_ALIGNMENT_LEFT, room_w / px, 24)
		if sz.y * px <= room_h and sz.x * px <= room_w + 0.01:
			break
		px *= 0.93
	# a left-aligned Label3D starts at its position: move it to the panel's left edge
	var left := Basis(Vector3.UP, yaw).x * -room_w * 0.5
	var l := _flat_label(parent, c + front + left + Vector3(0, height - 0.45, 0), body, 24, px, yaw, Color(0.95, 0.95, 0.95), room_w)
	l.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT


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
		target_yaw: float, text: String) -> void:
	LandmarkBuilder._prism(mb, mats.dev_pad, ground - Vector3(0, 0.05, 0), 1.0, 0.9, 0.15, 16, 0.0, false)
	LandmarkBuilder._prism(mb, mats.lamp, ground + Vector3(0, 0.1, 0), 0.6, 0.6, 0.02, 16, 0.0, false)
	var area := TeleportPad.new()
	area.name = "Pad_" + text.validate_node_name()
	area.position = ground + Vector3(0, 0.6, 0)
	area.target = target
	area.target_yaw = target_yaw
	area.collision_layer = 0
	area.collision_mask = 2       # the player
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 0.7
	cyl.height = 1.2
	cs.shape = cyl
	area.add_child(cs)
	parent.add_child(area)
	label(parent, ground + Vector3(0, 2.0, 0), text, 56, 0.008, 0.0, true, Color(0.6, 0.95, 1.0))


## A ladder against a wall: rails and rungs (visual) + a node in the "ladder" group the player
## climbs (see Player._ladder_in_reach). bottom: foot of the ladder on the ground, normal: out
## of the wall, top_y: height of the top of the wall.
static func ladder(mb: MeshBuilder, parent: Node, mats: Dictionary, bottom: Vector3, normal: Vector3, top_y: float) -> void:
	var side := normal.cross(Vector3.UP).normalized() * 0.25
	var off := normal * 0.12
	for s: float in [-1.0, 1.0]:
		AntennaBuilder.beam(mb, mats.metal, bottom + off + side * s, Vector3(bottom.x, top_y + 1.0, bottom.z) + off + side * s, 0.05)
	var y := bottom.y + 0.3
	while y < top_y + 0.9:
		AntennaBuilder.beam(mb, mats.metal, Vector3(bottom.x, y, bottom.z) + off - side, Vector3(bottom.x, y, bottom.z) + off + side, 0.035)
		y += 0.3
	var n := Node3D.new()
	n.name = "Ladder"
	n.position = bottom
	n.set_meta("bottom", bottom)
	n.set_meta("top", Vector3(bottom.x, top_y, bottom.z))
	n.set_meta("normal", normal)
	n.add_to_group("ladder", true)
	parent.add_child(n)
