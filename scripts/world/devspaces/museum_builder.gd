class_name MuseumBuilder
extends RefCounted
## The museum islet: the game's systems shown working, next to boards that explain them.
## The boards are generated from the code's own documentation at bake time (the docstring of
## every converter module in tools/, the header comment of every world builder script, the
## wave table of the sea shader, CHANGELOG.md for the history wall), so the museum never
## drifts from the code.
## Live exhibits: the player's body rules, a bobbing boat, a fish school, swaying algae,
## the alley-wall rule, and culling (visibility ranges and an occluder).

const PIPELINE := [
	["tools/convert_maps.py", "1 · CONVERTER"],
	["tools/sections.py", "2 · BUILDING SECTIONS"],
	["tools/coast.py", "3 · COAST"],
	["tools/mountain.py", "4 · MONTE CURRAL"],
	["tools/town.py", "5 · TOWN DETAILS"],
	["tools/islands.py", "6 · ISLANDS"],
]
const BUILDERS := [
	"scripts/world/terrain_builder.gd", "scripts/world/building_builder.gd", "scripts/world/road_builder.gd",
	"scripts/world/vegetation_builder.gd", "scripts/world/underwater_builder.gd", "scripts/world/sea_builder.gd",
	"scripts/world/port_builder.gd", "scripts/world/antenna_builder.gd", "scripts/world/wall_builder.gd",
	"scripts/world/bridge_builder.gd", "scripts/world/minimap_geometry.gd", "scripts/world/landmark_builder.gd",
]
const MAX_BODY := 520


static func build(map: MapData, mats: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "Museum"
	var isl := map.island("museum")
	if isl.is_empty():
		return root
	var mb := MeshBuilder.new()
	var y: float = isl.plateau
	var c: Vector2 = isl.center
	var half := map.island_flat_half(isl)
	var labels := Node3D.new()
	labels.name = "Labels"
	root.add_child(labels)
	var live := Node3D.new()
	live.name = "Exhibits"
	root.add_child(live)
	DevKit.floor_slab(mb, mats, c, half, y + 0.02)
	var at := func(u: float, v: float) -> Vector3:
		return Vector3(c.x + u, y, c.y + v)
	var north := Vector2(0, -1)

	# --- row 1: the map pipeline (converter docstrings) ----------------------------------------
	var u := -half.x + 3.0
	var step := (half.x * 2.0 - 6.0) / (PIPELINE.size() - 1)
	for e in PIPELINE:
		DevKit.plaque(mb, labels, mats, at.call(u, -half.y + 3.0), north, e[1], _python_doc(e[0]) + "\n[" + e[0] + "]", 4.2, 2.6)
		u += step

	# --- row 2: the world builders (script header comments) -----------------------------------
	u = -half.x + 3.0
	step = (half.x * 2.0 - 6.0) / 5.0
	for i in BUILDERS.size():
		var row := i / 6
		var col := i % 6
		var path: String = BUILDERS[i]
		DevKit.plaque(mb, labels, mats, at.call(-half.x + 3.0 + col * step, -half.y + 10.0 + row * 5.5), north,
			path.get_file().get_basename().to_upper().replace("_", " "), _gd_doc(path) + "\n[" + path + "]", 4.2, 2.6)

	# --- row 3: live exhibits -------------------------------------------------------------------
	var vrow := 4.0
	_body_rules(mb, live, labels, mats, at.call(-half.x + 5.0, vrow), north)
	_boat(mb, live, labels, mats, at.call(-half.x + 15.0, vrow), north)
	_fish_column(mb, live, labels, mats, at.call(-half.x + 25.0, vrow), north)
	_alley_rule(mb, labels, mats, at.call(-half.x + 37.0, vrow), north)
	_culling(mb, live, labels, mats, at.call(half.x - 14.0, vrow), north)
	DevKit.plaque(mb, labels, mats, at.call(half.x - 3.0, vrow + 9.0), north, "SEA SHADER", _sea_doc(), 3.6, 2.2)

	# --- row 4: history wall (CHANGELOG.md) --------------------------------------------------------
	var versions := _changelog()
	u = -half.x + 3.0
	step = (half.x * 2.0 - 6.0) / maxf(1.0, versions.size() - 1)
	for v in versions:
		DevKit.plaque(mb, labels, mats, at.call(u, half.y - 4.0), north, v[0], v[1], 4.4, 2.4)
		u += step

	DevKit.label(labels, at.call(-half.x + 2.0, -half.y - 2.0) + Vector3(0, 4.0, 0), "MUSEU  ·  HOW THE GAME WORKS", 128, 0.012,
		DevKit.yaw_facing(Vector2(-1, -0.3)), false, Color(1.0, 0.85, 0.35))
	GymBuilder._pads(mb, root, mats, map, at.call(-half.x + 12.0, half.y - 10.0), "museum")

	var mi := MeshInstance3D.new()
	mi.name = "MuseumMesh"
	mi.mesh = mb.commit()
	mi.visibility_range_end = 600.0
	root.add_child(mi)
	root.add_child(mb.make_collision_body("MuseumCollision"))
	print("[bake] museum: %d pipeline boards, %d builder boards, %d versions" % [PIPELINE.size(), BUILDERS.size(), versions.size()])
	return root


# ------------------------------------------------------------- documentation --

## First paragraph(s) of a Python module docstring.
static func _python_doc(path: String) -> String:
	var txt := FileAccess.get_file_as_string("res://" + path)
	var a := txt.find('"""')
	var b := txt.find('"""', a + 3)
	if a < 0 or b < 0:
		return "(no documentation)"
	return _tidy(txt.substr(a + 3, b - a - 3))


## Leading "##" comment block of a GDScript file.
static func _gd_doc(path: String) -> String:
	var lines := FileAccess.get_file_as_string("res://" + path).split("\n")
	var out := PackedStringArray()
	var started := false
	for l in lines:
		if l.begins_with("##"):
			out.append(l.substr(2).strip_edges())
			started = true
		elif started:
			break
	return _tidy("\n".join(out)) if not out.is_empty() else "(no documentation)"


static func _tidy(s: String) -> String:
	var lines := s.strip_edges().split("\n")
	var out := ""
	for l in lines:
		var t := l.strip_edges()
		if t.begins_with("- "):
			out += "\n• " + t.substr(2)
		elif t == "":
			out += "\n"
		else:
			out += (" " if not out.ends_with("\n") and out != "" else "") + t
	out = out.strip_edges()
	if out.length() > MAX_BODY:
		out = out.substr(0, MAX_BODY - 1).rstrip(" ,;") + "…"
	return out


## The wave table of the sea shader, read from the shader source.
static func _sea_doc() -> String:
	var src := FileAccess.get_file_as_string("res://shaders/sea.gdshader")
	var out := "Four travelling sine waves move the water close to the island (vertex shader) and its normals everywhere; colour and transparency come from the depth (terrain heights as a texture). Waves (direction x, z · wavelength m · amplitude):"
	var rx := RegEx.create_from_string("vec4\\(([-0-9.]+), ([-0-9.]+), ([-0-9.]+), ([-0-9.]+)\\)")
	for m in rx.search_all(src):
		out += "\n• %s, %s · %s m · %s" % [m.get_string(1), m.get_string(2), m.get_string(3), m.get_string(4)]
	return out


## [[title, body], ...] for every released version in CHANGELOG.md.
static func _changelog() -> Array:
	var lines := FileAccess.get_file_as_string("res://CHANGELOG.md").split("\n")
	var out := []
	var cur := {}           # {title, counts: {section: n}, firsts: [...]}, mutated in place
	var section := ""
	for l in lines:
		if l.begins_with("## ["):
			_flush_version(cur, out)
			cur = {}
			if not l.begins_with("## [Unreleased]"):
				cur = {"title": "v" + l.substr(4).replace("]", " ·").strip_edges(), "counts": {}, "firsts": []}
		elif cur.is_empty():
			continue
		elif l.begins_with("### "):
			section = l.substr(4).strip_edges()
			cur.counts[section] = 0
		elif l.begins_with("- "):
			cur.counts[section] = cur.counts.get(section, 0) + 1
			if section == "Added" and cur.firsts.size() < 4:
				var t := l.substr(2).replace("**", "")
				var cut := t.find(":")
				if cut > 0 and cut < 60:
					t = t.substr(0, cut)
				elif t.length() > 70:
					t = t.substr(0, 69) + "…"
				cur.firsts.append(t)
	_flush_version(cur, out)
	out.reverse()          # oldest first, left to right
	return out


static func _flush_version(cur: Dictionary, out: Array) -> void:
	if cur.is_empty():
		return
	var parts := PackedStringArray()
	for k in cur.counts:
		parts.append("%s %d" % [k, cur.counts[k]])
	var body := ", ".join(parts)
	for f in cur.firsts:
		body += "\n• " + f
	out.append([cur.title, body])


# ------------------------------------------------------------------ exhibits --

static func _body_rules(mb: MeshBuilder, parent: Node, labels: Node, mats: Dictionary, g: Vector3, face: Vector2) -> void:
	var P: Player = (load("res://scripts/player/player.gd") as GDScript).new()
	for e in [[P.stand_height, "standing"], [P.crouch_height, "crouched / rolling"]]:
		var h: float = e[0]
		var cap := MeshInstance3D.new()
		var cm := CapsuleMesh.new()
		cm.radius = P.radius
		cm.height = h
		cap.mesh = cm
		cap.material_override = mats.dev_ghost
		cap.position = g + Vector3(-1.0 if h > 1.5 else 1.0, h * 0.5, 0)
		parent.add_child(cap)
		DevKit.label(labels, cap.position + Vector3(0, h * 0.5 + 0.3, 0), "%.2f m\n%s" % [h, e[1]], 36, 0.005, 0.0, true)
	DevKit.plaque(mb, labels, mats, g + Vector3(0, 0, 3.0), face, "THE PLAYER'S BODY",
		"Capsule %.2f m × %.2f m radius. Walk %.1f, jog %.1f, sprint %.1f m/s. Jump %.2f m. Slopes up to 50°. Vault %.2f-%.2f m, grab %.2f-%.2f m above the feet. Swim from %.2f m of water, %.0f s of air. [scripts/player/player.gd]" % [
		P.stand_height, P.radius, P.walk_speed, P.jog_speed, P.sprint_speed, P.jump_height, P.vault_min, P.vault_max,
		P.grab_min, P.grab_max, P.swim_depth, P.max_oxygen], 3.6, 2.2)
	P.free()


static func _boat(mb: MeshBuilder, parent: Node, labels: Node, mats: Dictionary, g: Vector3, face: Vector2) -> void:
	LandmarkBuilder._box(mb, mats.dev_grey, g, Vector3(5.0, 0.6, 7.0), Vector2.RIGHT, true)
	LandmarkBuilder._box(mb, mats.water, g + Vector3(0, 0.6, 0), Vector3(4.6, 0.02, 6.6), Vector2.RIGHT, false)
	var bob := BoatBob.new()
	bob.position = g + Vector3(0, 0.65, 0)
	var mi := MeshInstance3D.new()
	mi.mesh = PortBuilder.boat_mesh(mats, Color(0.12, 0.35, 0.62), Color(0.95, 0.85, 0.2), true)
	bob.add_child(mi)
	parent.add_child(bob)
	DevKit.plaque(mb, labels, mats, g + Vector3(0, 0, 4.5), face, "BOATS BOB",
		"BoatBob (scripts/world/boat_bob.gd) heaves, rolls and pitches each boat with a few slow sine waves, out of phase per boat. No physics: cheap enough for every boat in the port.", 3.4, 1.6)


static func _fish_column(mb: MeshBuilder, parent: Node, labels: Node, mats: Dictionary, g: Vector3, face: Vector2) -> void:
	var glass := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 2.2
	cyl.bottom_radius = 2.2
	cyl.height = 3.0
	glass.mesh = cyl
	glass.material_override = mats.aquarium_glass
	glass.position = g + Vector3(0, 1.8, 0)
	parent.add_child(glass)
	LandmarkBuilder._prism(mb, mats.dev_grey, g, 2.4, 2.4, 0.3, 16, 0.0, true)
	LandmarkBuilder._prism(mb, mats.sand, g + Vector3(0, 0.3, 0), 2.2, 2.2, 0.02, 16, 0.0, false)
	var xforms := []
	var custom := PackedFloat32Array()
	for i in 10:
		xforms.append(Transform3D(Basis().scaled(Vector3(1.5, 1.5, 1.5)), g + Vector3(0, 1.4 + 0.15 * (i % 5), 0)))
		custom.append_array([0.8 + 0.08 * i, 0.9, i * 0.6, 0.35])
	var fish := VegetationBuilder._multimesh("MuseumFish", UnderwaterBuilder._fish_mesh(mats.fish), xforms, 90.0, false)
	fish.custom = custom
	fish.extra_cull_margin = 3.0
	parent.add_child(fish)
	for k in 5:
		var a := TAU * k / 5.0
		ZooBuilder._mesh(parent, UnderwaterBuilder._kelp_mesh(mats.kelp, 2.2), g + Vector3(cos(a) * 1.5, 0.3, sin(a) * 1.5), "kelp")
	DevKit.plaque(mb, labels, mats, g + Vector3(0, 0, 3.5), face, "FISH & ALGAE ON THE GPU",
		"Each fish circles its school's centre in the vertex shader (shaders/fish.gdshader): orbit, speed, phase and colour come per instance (INSTANCE_CUSTOM). Algae bend in shaders/sway.gdshader. The CPU does nothing per frame.", 3.6, 1.8)


static func _alley_rule(mb: MeshBuilder, labels: Node, mats: Dictionary, g: Vector3, face: Vector2) -> void:
	for e in [[0.0, 3.0, true], [9.0, 6.0, false]]:
		var x0: float = g.x + e[0]
		var gap: float = e[1]
		var w: Material = mats.walls[1]
		for s: float in [0.0, 1.0]:
			var cx := x0 + s * (3.0 + gap)
			var fp := PackedVector2Array([Vector2(cx - 1.5, g.z - 2.5), Vector2(cx + 1.5, g.z - 2.5), Vector2(cx + 1.5, g.z + 2.5), Vector2(cx - 1.5, g.z + 2.5)])
			BuildingBuilder._building(mb, {"footprint": fp, "base": g.y, "top_ground": g.y, "height": 6.0, "storeys": 2, "parapet": 0.5,
				"upper_height": 0.0, "roof": []}, w, mats.roof, [])
		if e[2]:
			WallBuilder._alley(mb, {"a": Vector2(x0 + 1.4, g.z - 2.3), "b": Vector2(x0 + 1.6 + gap, g.z - 2.3), "base": g.y, "height": 3.7, "door": false}, mats)
		DevKit.label(labels, Vector3(x0 + 1.5 + gap * 0.5, g.y + 4.4, g.z - 2.6), "gap %.0f m: %s" % [gap, "walled" if e[2] else "open (it's a lane)"], 36, 0.005, DevKit.yaw_facing(face))
	DevKit.plaque(mb, labels, mats, Vector3(g.x + 6.0, g.y, g.z + 4.5), face, "ALLEY WALLS",
		"tools/town.py closes gaps narrower than 4.5 m between neighbouring houses where they open onto the street (morphological closing of the footprints). Gaps a road runs through are left open.", 3.6, 1.6)


static func _culling(mb: MeshBuilder, parent: Node, labels: Node, mats: Dictionary, g: Vector3, face: Vector2) -> void:
	var k := 0
	for r: float in [15.0, 30.0, 45.0, 60.0]:
		var p := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.6, 2.0, 0.6)
		p.mesh = bm
		p.material_override = mats.dev_orange
		p.position = g + Vector3(-4.5 + k * 1.5, 1.0, -1.0)
		p.visibility_range_end = r
		parent.add_child(p)
		DevKit.label(labels, p.position + Vector3(0, 1.4, 0), "%.0f m" % r, 32, 0.005, 0.0, true).visibility_range_end = 200.0
		k += 1
	# an occluder wall hiding a crowd of spheres behind it
	LandmarkBuilder._box(mb, mats.dev_panel, g + Vector3(3.0, 0, 0), Vector3(5.0, 3.5, 0.3), Vector2.RIGHT, true)
	var oc := BoxOccluder3D.new()
	oc.size = Vector3(4.8, 3.3, 0.1)
	var oi := OccluderInstance3D.new()
	oi.occluder = oc
	oi.position = g + Vector3(3.0, 1.75, 0)
	parent.add_child(oi)
	var sphere := SphereMesh.new()
	sphere.radius = 0.3
	sphere.height = 0.6
	for i in 12:
		var s := MeshInstance3D.new()
		s.mesh = sphere
		s.material_override = mats.dev_green
		s.position = g + Vector3(1.2 + (i % 4) * 1.2, 0.4 + (i / 4) * 0.9, 1.2)
		parent.add_child(s)
	DevKit.plaque(mb, labels, mats, g + Vector3(0, 0, -4.0), face, "CULLING",
		"Frustum: the world is cut into 64-96 m chunks. Distance: small things fade out (the orange posts vanish at 15/30/45/60 m; signs 90 m, roof clutter 220 m, fish 55 m). Occlusion: every chunk of houses has an occluder made of its walls; the renderer skips what they hide, like the spheres behind this wall.", 3.8, 2.2)
