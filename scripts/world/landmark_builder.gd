class_name LandmarkBuilder
extends RefCounted
## Landmarks from OpenStreetMap (see tools/osm_landmarks.py):
##  - the three featured buildings: police station, hospital, fire station (colour bands, big
##    signs, doors, flag, roof cross, hose tower) + minimap blips
##  - name signs on shops, churches, schools...; bell towers on churches; the radio mast on
##    the communication tower (Monte Curral)
##  - stadium (perimeter wall, floodlights), sports pitches (surface, lines, goals/net),
##    plazas, swimming pools, monuments
## Geometry is merged per 64 m chunk; small solid parts get trimesh collision.

const CHUNK := 64.0
const SIGN_RANGE := 90.0           # small name signs fade out beyond this
const FEATURE_RANGE := 450.0
const LINE_W := 0.12

# sign colours: [panel, text]
const SIGN_STYLE := {
	"police": [Color(0.07, 0.18, 0.52), Color(1, 1, 1)],
	"hospital": [Color(0.97, 0.97, 0.97), Color(0.78, 0.05, 0.05)],
	"fire_station": [Color(0.72, 0.07, 0.04), Color(1, 1, 1)],
	"church": [Color(0.36, 0.24, 0.15), Color(1.0, 0.93, 0.75)],
	"school": [Color(0.10, 0.30, 0.55), Color(1, 1, 1)],
	"civic": [Color(0.15, 0.20, 0.30), Color(1, 1, 1)],
	"market": [Color(0.10, 0.42, 0.22), Color(1, 1, 1)],
	"hotel": [Color(0.45, 0.10, 0.18), Color(1.0, 0.92, 0.75)],
	"stadium": [Color(0.10, 0.35, 0.18), Color(1, 1, 1)],
	"port": [Color(0.05, 0.28, 0.52), Color(1, 1, 1)],
	"default": [Color(0.13, 0.13, 0.15), Color(1.0, 0.95, 0.80)],
}


static func build(map: MapData, mats: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "Landmarks"
	var signs := Node3D.new()
	signs.name = "Signs"
	root.add_child(signs)
	var blips := Node3D.new()
	blips.name = "Blips"
	root.add_child(blips)
	var ctx := {"map": map, "m": mats, "chunks": {}, "signs": signs, "blips": blips, "panel_mats": {},
		"planar": {mats.plaza: true, mats.track: true, mats.tartan: true}}

	for b in map.buildings:
		match b.feature:
			"police":
				_police(ctx, b)
			"hospital":
				_hospital(ctx, b)
			"fire_station":
				_fire_station(ctx, b)
		if b.kind == "church" and not b.compound:
			_church(ctx, b)
		elif b.kind == "tower":
			_mast(ctx, b)
		if b.feature == "" and b.has("front") and not b.signs.is_empty():
			_name_signs(ctx, b)
	var n_pitch := 0
	ctx.done = {}     # pitches already built (inside a stadium)
	for a in map.areas:
		if a.kind == "stadium":
			_stadium(ctx, a)
	for a in map.areas:
		match a.kind:
			"pitch":
				if not ctx.done.has(a.center):
					_pitch(ctx, a)
				n_pitch += 1
			"plaza":
				_drape(ctx, mats.plaza, a.polygon, 0.03)
			"pool":
				_pool(ctx, a)
	for p in map.points:
		var pos := _free_spot(map, p.pos, 2.5)
		match p.kind:
			"obelisk":
				_obelisk(ctx, pos)
			"statue":
				_statue(ctx, pos)

	for key in ctx.chunks:
		var mb: MeshBuilder = ctx.chunks[key]
		var mi := MeshInstance3D.new()
		mi.name = "Landmarks_%d_%d" % [key.x, key.y]
		mi.mesh = mb.commit()
		root.add_child(mi)
		var body := mb.make_collision_body("Collision_%d_%d" % [key.x, key.y])
		if body:
			root.add_child(body)
	print("[bake] landmarks: %d signs, %d pitches, %d blips" % [signs.get_child_count(), n_pitch,
		blips.get_child_count()])
	return root


# ------------------------------------------------------------ featured buildings --

static func _police(ctx: Dictionary, b: Dictionary) -> void:
	var m: Dictionary = ctx.m
	_band(ctx, b, m.police_blue)
	_blip(ctx, b, "police")
	if not b.has("front"):
		return
	var f: Dictionary = b.front
	_door(ctx, b, f.pos, 2.4, 2.6, m.glass)
	_title_sign(ctx, b, "police")
	# flagpole with the Cape Verde flag in front of the building
	var right := _right(f.normal)
	var side := minf(f.length * 0.5 - 2.0, 7.0)
	var p: Vector2 = f.pos + f.normal * 3.0 + right * side
	var mb := _chunk(ctx, p)
	var y := _ground(ctx, p)
	_prism(mb, m.metal, Vector3(p.x, y - 0.2, p.y), 0.07, 0.05, 8.5, 8, 0.0, true)
	var fb := Vector3(p.x, y + 6.9, p.y) + Vector3(right.x, 0, right.y) * 1.05
	_box(mb, m.flag_blue, fb, Vector3(2.0, 1.3, 0.03), right, false)
	for s in [[0.325, m.flag_white], [0.433, m.flag_red], [0.542, m.flag_white]]:
		_box(mb, s[1], fb + Vector3.UP * s[0], Vector3(2.0, 0.108, 0.05), right, false)


static func _hospital(ctx: Dictionary, b: Dictionary) -> void:
	var m: Dictionary = ctx.m
	_band(ctx, b, m.hospital_red)
	# big red cross on the roof (seen from above and from the hills)
	var roof := _roof_y(b)
	var right := _right(b.front.normal) if b.has("front") else Vector2.RIGHT
	var ext := _extent(b.footprint, right)
	var s := clampf(minf(ext.x, ext.y) * 0.55, 3.0, 9.0)
	var mb := _chunk(ctx, b.center)
	var c := Vector3(b.center.x, roof + 0.02, b.center.y)
	_box(mb, m.white, c, Vector3(s, 0.05, s), right, false)
	_box(mb, m.hospital_red, c + Vector3.UP * 0.03, Vector3(s * 0.75, 0.05, s * 0.24), right, false)
	_box(mb, m.hospital_red, c + Vector3.UP * 0.03, Vector3(s * 0.24, 0.05, s * 0.75), right, false)
	if b.has("front"):
		var f: Dictionary = b.front
		_door(ctx, b, f.pos, 2.6, 2.6, m.glass)
		var title_w := _title_sign(ctx, b, "hospital")
		# red cross panel next to the title
		var g := _ground(ctx, f.pos)
		var y := minf(g + 3.4, roof - 0.8)
		var off := clampf(title_w * 0.5 + 0.9, 0.0, f.length * 0.5 - 0.6)
		var p: Vector2 = f.pos + _right(f.normal) * off + f.normal * 0.05
		var n3 := Vector3(f.normal.x, 0, f.normal.y)
		var pc := Vector3(p.x, y - 0.6, p.y)
		var mbf := _chunk(ctx, p)
		var r2 := _right(f.normal)
		_box(mbf, m.white, pc, Vector3(1.2, 1.2, 0.1), r2, false)
		_box(mbf, m.hospital_red, pc + Vector3.UP * 0.45 + n3 * 0.04, Vector3(0.85, 0.3, 0.06), r2, false)
		_box(mbf, m.hospital_red, pc + Vector3.UP * 0.18 + n3 * 0.04, Vector3(0.3, 0.85, 0.06), r2, false)
	_blip(ctx, b, "hospital")


static func _fire_station(ctx: Dictionary, b: Dictionary) -> void:
	var m: Dictionary = ctx.m
	_band(ctx, b, m.white)
	_blip(ctx, b, "fire_station")
	if not b.has("front"):
		return
	var f: Dictionary = b.front
	var right := _right(f.normal)
	var roof := _roof_y(b)
	# hose drying tower at one end of the front
	var tp: Vector2 = f.pos + right * (f.length * 0.5 - 2.0) - f.normal * 1.9
	var mb := _chunk(ctx, tp)
	var y0: float = b.base - 0.5
	var th := roof + 7.0 - y0
	_box(mb, m.fire_wall, Vector3(tp.x, y0, tp.y), Vector3(3.4, th, 3.4), right, true)
	_box(mb, m.white, Vector3(tp.x, y0 + th, tp.y), Vector3(3.9, 0.35, 3.9), right, true)
	_box(mb, m.white, Vector3(tp.x, y0 + th - 2.2, tp.y), Vector3(3.5, 0.5, 3.5), right, false)
	# garage doors along the rest of the front
	var free: float = f.length - 4.5
	var count := clampi(int(free / 4.6), 1, 3)
	var start: float = -f.length * 0.5 + 0.8 + (free - count * 4.6) * 0.5
	for k in count:
		var dp: Vector2 = f.pos + right * (start + 2.3 + k * 4.6)
		_door(ctx, b, dp, 3.8, 3.9, m.garage)
		var g := _ground(ctx, dp)
		var mbd := _chunk(ctx, dp)
		for r in 6:   # horizontal ribs on the roller doors
			var rp: Vector2 = dp + f.normal * 0.1
			_box(mbd, m.garage_rib, Vector3(rp.x, g + 0.45 + r * 0.6, rp.y), Vector3(3.6, 0.07, 0.05), right, false)
	_title_sign(ctx, b, "fire_station", start + count * 2.3)


## The big title sign of a featured building (+ its real name underneath). Returns its width.
static func _title_sign(ctx: Dictionary, b: Dictionary, style: String, along := 0.0) -> float:
	var f: Dictionary = b.front
	var roof := _roof_y(b)
	var g := _ground(ctx, f.pos)
	if style == "fire_station":   # above the garage doors, wherever the street slopes
		var right := _right(f.normal)
		for k in 5:
			g = maxf(g, _ground(ctx, f.pos + right * (k / 4.0 - 0.5) * f.length))
	var y := minf(g + (5.3 if style == "fire_station" else 3.5), roof - 0.75)
	var p: Vector2 = f.pos + _right(f.normal) * along
	var max_w: float = f.length - 1.0 - absf(along) * 2.0
	var w := _sign(ctx, p, y, f.normal, b.title, style, 96, 0.0085, max_w, FEATURE_RANGE)
	if b.name != "" and b.name.to_upper() != b.title:
		_sign(ctx, p, y - 0.95, f.normal, b.name, style, 64, 0.0045, max_w, SIGN_RANGE * 1.5)
	return w


# --------------------------------------------------------------- other buildings --

static func _name_signs(ctx: Dictionary, b: Dictionary) -> void:
	var f: Dictionary = b.front
	var n: int = b.signs.size()
	var style: String = b.kind if SIGN_STYLE.has(b.kind) else "default"
	var g := _ground(ctx, f.pos)
	var y := minf(g + 2.9, _roof_y(b) - 0.6)
	for i in n:
		var along: float = (i - (n - 1) * 0.5) * f.length / n
		var p: Vector2 = f.pos + _right(f.normal) * along
		# bigger letters on big facades (malls, markets), visible from further away
		var k := clampf(f.length / n / 14.0, 1.0, 2.5)
		_sign(ctx, p, y + (k - 1.0) * 0.5, f.normal, b.signs[i], style, 64, 0.0055 * k, f.length / n - 0.8,
			SIGN_RANGE * k)


static func _church(ctx: Dictionary, b: Dictionary) -> void:
	var m: Dictionary = ctx.m
	var normal: Vector2 = b.front.normal if b.has("front") else Vector2(0, 1)
	var pos: Vector2 = b.front.pos if b.has("front") else b.center
	var right := _right(normal)
	var ext := _extent(b.footprint, right)
	var s := clampf(minf(ext.x, ext.y) * 0.45, 2.4, 4.0)
	var c := pos - normal * (s * 0.5 + 0.1)
	var mb := _chunk(ctx, c)
	var y0: float = b.base - 0.5
	var top := _roof_y(b) + 6.0
	_box(mb, m.church_wall, Vector3(c.x, y0, c.y), Vector3(s, top - y0, s), right, true)
	_box(mb, m.white, Vector3(c.x, top - 2.2, c.y), Vector3(s + 0.2, 0.25, s + 0.2), right, false)
	_box(mb, m.bell_dark, Vector3(c.x, top - 1.9, c.y), Vector3(s + 0.02, 1.3, s * 0.4), right, false)
	_box(mb, m.bell_dark, Vector3(c.x, top - 1.9, c.y), Vector3(s * 0.4, 1.3, s + 0.02), right, false)
	_prism(mb, m.roof_tile, Vector3(c.x, top, c.y), s * 0.74, 0.04, 2.6, 4, right.angle() + PI / 4.0, true)
	var cy := top + 2.5
	_box(mb, m.white, Vector3(c.x, cy, c.y), Vector3(0.14, 1.5, 0.14), right, false)
	_box(mb, m.white, Vector3(c.x, cy + 0.85, c.y), Vector3(0.8, 0.14, 0.14), right, false)


## Radio mast on the communication tower building (Monte Curral).
static func _mast(ctx: Dictionary, b: Dictionary) -> void:
	var m: Dictionary = ctx.m
	var mb := _chunk(ctx, b.center)
	var y := _roof_y(b) + 0.4
	const H := 36.0
	const SEG := 6
	for i in SEG:
		var r0: float = lerpf(1.5, 0.35, float(i) / SEG)
		var r1: float = lerpf(1.5, 0.35, float(i + 1) / SEG)
		_prism(mb, m.mast_red if i % 2 == 0 else m.white, Vector3(b.center.x, y + i * H / SEG, b.center.y),
			r0, r1, H / SEG, 4, PI / 4.0, i == 0)
	for h in [12.0, 22.0, 30.0]:
		var r: float = lerpf(1.5, 0.35, h / H) + 0.6
		_box(mb, m.metal, Vector3(b.center.x, y + h, b.center.y), Vector3(r * 2, 0.15, r * 2), Vector2.RIGHT, false)
	_prism(mb, m.metal, Vector3(b.center.x, y + H, b.center.y), 0.06, 0.03, 5.0, 6, 0.0, false)
	_box(mb, m.beacon, Vector3(b.center.x, y + H + 5.0, b.center.y), Vector3(0.35, 0.35, 0.35), Vector2.RIGHT, false)


# ------------------------------------------------------------------------- areas --

static func _pitch(ctx: Dictionary, a: Dictionary, in_stadium := false) -> void:
	var m: Dictionary = ctx.m
	var sport: String = a.get("sport", "")
	var surface: Material = m.turf if sport == "soccer" or in_stadium else (m.court if sport == "tennis" else m.dirt_pitch)
	var U := Vector2.from_angle(a.angle)
	var V := Vector2(-U.y, U.x)
	var c: Vector2 = a.center
	var hl: float = a.size.x * 0.5
	var hw: float = a.size.y * 0.5
	var L := func(u: float, v: float) -> Vector2: return c + U * u + V * v
	_drape(ctx, surface, PackedVector2Array([L.call(-hl, -hw), L.call(hl, -hw), L.call(hl, hw), L.call(-hl, hw)]), 0.05)
	var lift := 0.08
	var ll := hl - 1.0
	var lw := hw - 1.0
	var line := func(u0: float, v0: float, u1: float, v1: float) -> void:
		_drape_line(ctx, m.line, L.call(u0, v0), L.call(u1, v1), LINE_W, lift)
	# outline + halfway line
	line.call(-ll, -lw, ll, -lw)
	line.call(-ll, lw, ll, lw)
	line.call(-ll, -lw, -ll, lw)
	line.call(ll, -lw, ll, lw)
	line.call(0, -lw, 0, lw)
	if sport == "tennis":
		var sl := ll * 0.54
		line.call(-sl, -lw * 0.75, -sl, lw * 0.75)
		line.call(sl, -lw * 0.75, sl, lw * 0.75)
		line.call(-sl, 0, sl, 0)
		var mb := _chunk(ctx, c)
		var p0: Vector2 = L.call(0, -lw - 0.4)
		var p1: Vector2 = L.call(0, lw + 0.4)
		var len := p0.distance_to(p1)
		var mid := (p0 + p1) * 0.5
		_box(mb, m.net, Vector3(mid.x, _ground(ctx, mid), mid.y), Vector3(len, 1.0, 0.05), V, true)
		return
	# football: centre circle, penalty and goal areas, goals
	var r := minf(9.15, lw * 0.27)
	const SEG := 28
	for i in SEG:
		var a0 := TAU * i / SEG
		var a1 := TAU * (i + 1) / SEG
		line.call(cos(a0) * r, sin(a0) * r, cos(a1) * r, sin(a1) * r)
	var pd := minf(16.5, ll * 0.3)
	var pw := minf(20.15, lw * 0.6)
	var gd := pd * 0.33
	var gw := pw * 0.45
	for s in [-1.0, 1.0]:
		line.call(s * ll, -pw, s * (ll - pd), -pw)
		line.call(s * ll, pw, s * (ll - pd), pw)
		line.call(s * (ll - pd), -pw, s * (ll - pd), pw)
		line.call(s * ll, -gw, s * (ll - gd), -gw)
		line.call(s * ll, gw, s * (ll - gd), gw)
		line.call(s * (ll - gd), -gw, s * (ll - gd), gw)
		_goal(ctx, L.call(s * ll, 0), U * s, V, minf(7.32, lw * 0.5), 2.44 if ll > 40.0 else 2.0)


static func _goal(ctx: Dictionary, p: Vector2, out: Vector2, side: Vector2, width: float, height: float) -> void:
	var m: Dictionary = ctx.m
	var mb := _chunk(ctx, p)
	var g := _ground(ctx, p)
	const T := 0.12
	const DEPTH := 1.6
	for s in [-1.0, 1.0]:
		var q: Vector2 = p + side * s * width * 0.5
		_box(mb, m.white, Vector3(q.x, g - 0.1, q.y), Vector3(T, height + 0.1, T), side, true)
		var back := q + out * DEPTH
		_box(mb, m.white, Vector3(back.x, g - 0.1, back.y), Vector3(T * 0.6, height * 0.7, T * 0.6), side, true)
		var mid := q + out * DEPTH * 0.5
		_box(mb, m.white, Vector3(mid.x, g + height - T, mid.y), Vector3(T * 0.6, T * 0.6, DEPTH), side, false)
	_box(mb, m.white, Vector3(p.x, g + height - T, p.y), Vector3(width + T, T, T), side, true)
	var bp := p + out * DEPTH
	_box(mb, m.net, Vector3(bp.x, g, bp.y), Vector3(width, height * 0.7, 0.03), side, false)


static func _stadium(ctx: Dictionary, a: Dictionary) -> void:
	var map: MapData = ctx.map
	var m: Dictionary = ctx.m
	var poly: PackedVector2Array = a.polygon
	# running track/dirt ground over the whole site, then the pitch inside it
	_drape(ctx, m.track, poly, 0.02)
	var pitch := {}
	for other in map.areas:
		if other.kind == "pitch" and Geometry2D.is_point_in_polygon(other.center, poly):
			pitch = other
	var lay := StadiumBuilder.layout(map)
	if not pitch.is_empty():
		ctx.done[pitch.center] = true
		_pitch(ctx, pitch, true)
		var U := Vector2.from_angle(pitch.angle)
		var V := Vector2(-U.y, U.x)
		# floodlights in the corners, outside the running track
		for su in [-1.0, 1.0]:
			for sv in [-1.0, 1.0]:
				var q: Vector2 = pitch.center + U * su * (pitch.size.x * 0.5 + 12.0) + V * sv * (pitch.size.y * 0.5 + 15.0)
				if map.inside_building(q, 1.0) or map.road_clearance(q, true) < 1.0 or not Geometry2D.is_point_in_polygon(q, poly):
					continue
				_floodlight(ctx, q, pitch.center)
	if not lay.is_empty():
		StadiumBuilder.build(ctx, lay)
	# perimeter wall (too tall to jump or climb), with gaps where roads or buildings meet it,
	# a small pedestrian gate by the nearest road and the players' entrance behind the stand
	var mb := _chunk(ctx, poly[0])
	var pieces := []
	for i in poly.size():
		var p0 := poly[i]
		var p1 := poly[(i + 1) % poly.size()]
		var n := maxi(1, ceili(p0.distance_to(p1) / 2.0))
		for k in n:
			pieces.append([p0.lerp(p1, float(k) / n), p0.lerp(p1, float(k + 1) / n)])
	var gate := -1
	var gate_d := INF
	var built := 0
	for i in pieces.size():
		var mid: Vector2 = (pieces[i][0] + pieces[i][1]) * 0.5
		var d := map.road_clearance(mid, true)
		if d < gate_d:
			gate_d = d
			gate = i
	for i in pieces.size():
		var a0: Vector2 = pieces[i][0]
		var a1: Vector2 = pieces[i][1]
		var mid := (a0 + a1) * 0.5
		if map.road_clearance(mid, true) < 0.6 or map.inside_building(mid, 0.4) or i == gate:
			continue
		if not lay.is_empty():
			# players' entrance: the wall opens where the corridor under the stand points
			var rel: Vector2 = mid - lay.c
			if absf(rel.dot(lay.U)) < 3.6 and rel.dot(lay.V) * lay.side > lay.d_back:
				continue
		var y := _ground(ctx, mid)
		_box(_chunk(ctx, mid), m.stadium_wall, Vector3(mid.x, y - 0.6, mid.y),
			Vector3(a0.distance_to(a1) + 0.06, StadiumBuilder.WALL_H + 0.6, 0.3), (a1 - a0).normalized(), true)
		built += 1
	# small gate: one wall piece wide, posts and a lintel, the name on the wall above it
	if gate >= 0 and a.name != "":
		var g0: Vector2 = pieces[gate][0]
		var g1: Vector2 = pieces[gate][1]
		var dir := (g1 - g0).normalized()
		var out := Vector2(dir.y, -dir.x)
		var centroid := Vector2.ZERO
		for p in poly:
			centroid += p
		centroid /= poly.size()
		if out.dot((g0 + g1) * 0.5 - centroid) < 0.0:
			out = -out
		var gm := (g0 + g1) * 0.5
		var gy := maxf(_ground(ctx, g0), _ground(ctx, g1))
		var mbg := _chunk(ctx, gm)
		for q in [g0, g1]:
			_box(mbg, m.stadium_wall, Vector3(q.x, _ground(ctx, q) - 0.6, q.y), Vector3(0.6, gy - _ground(ctx, q) + StadiumBuilder.WALL_H + 1.4, 0.6), dir, true)
		_box(mbg, m.stadium_wall, Vector3(gm.x, gy + 2.5, gm.y), Vector3(g0.distance_to(g1) + 0.6, StadiumBuilder.WALL_H - 2.5, 0.4), dir, true)
		_sign(ctx, gm + out * 0.25, gy + 3.5, out, a.name.to_upper(), "stadium", 80, 0.0065,
			10.0, FEATURE_RANGE)
	var blip := Marker3D.new()
	blip.name = "Blip_stadium"
	var cpos: Vector2 = pitch.center if not pitch.is_empty() else poly[0]
	blip.position = Vector3(cpos.x, _ground(ctx, cpos), cpos.y)
	blip.set_meta("blip", "stadium")
	blip.set_meta("label", a.name)
	blip.add_to_group("map_blip", true)
	ctx.blips.add_child(blip)


static func _floodlight(ctx: Dictionary, p: Vector2, target: Vector2) -> void:
	var m: Dictionary = ctx.m
	var mb := _chunk(ctx, p)
	var g := _ground(ctx, p)
	const H := 20.0
	_prism(mb, m.metal, Vector3(p.x, g - 0.3, p.y), 0.28, 0.16, H + 0.3, 8, 0.0, true)
	var to := (target - p).normalized()
	var side := Vector2(-to.y, to.x)
	var head := Vector3(p.x, g + H, p.y)
	_box(mb, m.metal, head, Vector3(3.2, 1.8, 0.35), side, false)
	_box(mb, m.lamp, head + Vector3(to.x, 0, to.y) * 0.2 + Vector3.UP * 0.15, Vector3(2.9, 1.5, 0.05), side, false)


static func _pool(ctx: Dictionary, a: Dictionary) -> void:
	var m: Dictionary = ctx.m
	var poly: PackedVector2Array = a.polygon
	var top := -INF
	var low := INF
	var deck_polys := Geometry2D.offset_polygon(poly, 1.2, Geometry2D.JOIN_MITER)
	if deck_polys.is_empty():
		return
	var deck: PackedVector2Array = deck_polys[0]
	for p in deck:
		top = maxf(top, _ground(ctx, p))
		low = minf(low, _ground(ctx, p))
	top += 0.15
	var mb := _chunk(ctx, poly[0])
	_flat_poly(mb, m.pool_deck, deck, top, true)
	_flat_poly(mb, m.water, poly, top + 0.015, false)
	for i in deck.size():
		var p0 := deck[i]
		var p1 := deck[(i + 1) % deck.size()]
		var d := (p1 - p0).normalized()
		var n := Vector3(d.y, 0, -d.x)
		if Geometry2D.is_point_in_polygon((p0 + p1) * 0.5 + Vector2(n.x, n.z) * 0.1, deck):
			n = -n
		mb.add_quad(m.pool_deck, Vector3(p0.x, top, p0.y), Vector3(p1.x, top, p1.y),
			Vector3(p1.x, low - 0.3, p1.y), Vector3(p0.x, low - 0.3, p0.y), n,
			Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, true)


# ------------------------------------------------------------------------ points --

static func _obelisk(ctx: Dictionary, p: Vector2) -> void:
	var m: Dictionary = ctx.m
	var mb := _chunk(ctx, p)
	var g := _ground(ctx, p)
	_box(mb, m.stone, Vector3(p.x, g - 0.3, p.y), Vector3(2.6, 1.3, 2.6), Vector2.RIGHT, true)
	_box(mb, m.stone, Vector3(p.x, g + 1.0, p.y), Vector3(1.8, 0.5, 1.8), Vector2.RIGHT, true)
	_prism(mb, m.stone, Vector3(p.x, g + 1.5, p.y), 0.7, 0.32, 6.5, 4, PI / 4.0, true)
	_prism(mb, m.stone, Vector3(p.x, g + 8.0, p.y), 0.32, 0.0, 0.6, 4, PI / 4.0, false)


## Monument with a figure with open arms (OSM: subject Jesus Christ).
static func _statue(ctx: Dictionary, p: Vector2) -> void:
	var m: Dictionary = ctx.m
	var mb := _chunk(ctx, p)
	var g := _ground(ctx, p)
	_box(mb, m.stone, Vector3(p.x, g - 0.3, p.y), Vector3(3.0, 0.8, 3.0), Vector2.RIGHT, true)
	_box(mb, m.stone, Vector3(p.x, g + 0.5, p.y), Vector3(2.0, 2.2, 2.0), Vector2.RIGHT, true)
	var y := g + 2.7
	_prism(mb, m.statue, Vector3(p.x, y, p.y), 0.6, 0.3, 2.3, 10, 0.0, true)
	_box(mb, m.statue, Vector3(p.x, y + 1.75, p.y), Vector3(2.6, 0.3, 0.32), Vector2.RIGHT, false)
	_prism(mb, m.statue, Vector3(p.x, y + 2.3, p.y), 0.24, 0.2, 0.5, 10, 0.0, false)


# ----------------------------------------------------------------------- helpers --

## Nearest point to p (within 25 m) that is off the roads/sidewalks and outside buildings.
## OSM points for monuments often sit on a junction or the edge of a block.
static func _free_spot(map: MapData, p: Vector2, clearance: float) -> Vector2:
	for ring in 26:
		var n := maxi(1, ring * 6)
		for k in n:
			var q := p + Vector2.from_angle(TAU * k / n) * ring
			if map.road_clearance(q, true) > clearance and not map.inside_building(q, clearance):
				return q
	return p


static func _blip(ctx: Dictionary, b: Dictionary, kind: String) -> void:
	var mk := Marker3D.new()
	mk.name = "Blip_" + kind
	mk.position = Vector3(b.center.x, b.top_ground, b.center.y)
	mk.set_meta("blip", kind)
	mk.set_meta("label", b.name)
	mk.add_to_group("map_blip", true)
	ctx.blips.add_child(mk)


## Sign panel + Label3D on a wall. p: point on the wall, y: centre height, normal: outward.
## Returns the panel width.
static func _sign(ctx: Dictionary, p: Vector2, y: float, normal: Vector2, text: String, style: String,
		font_size: int, pixel_size: float, max_w: float, vis_range: float) -> float:
	var font := ThemeDB.fallback_font
	var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x * pixel_size
	max_w = maxf(max_w, 1.0)
	var pad := font_size * pixel_size * 0.35
	if tw + 2.0 * pad > max_w:
		var k := max_w / (tw + 2.0 * pad)
		pixel_size *= k
		tw *= k
		pad *= k
	var th := font.get_height(font_size) * pixel_size
	var colors: Array = SIGN_STYLE.get(style, SIGN_STYLE.default)
	var n3 := Vector3(normal.x, 0, normal.y)
	var right := _right(normal)
	var w := tw + 2.0 * pad
	var h := th + pad
	var mb := _chunk(ctx, p)
	_box(mb, _panel_mat(ctx, colors[0]), Vector3(p.x, y - h * 0.5, p.y) + n3 * 0.06, Vector3(w, h, 0.12), right, false)
	var lbl := Label3D.new()
	lbl.name = "Sign_%d" % ctx.signs.get_child_count()
	lbl.text = text
	lbl.font_size = font_size
	lbl.pixel_size = pixel_size
	lbl.modulate = colors[1]
	lbl.outline_size = 0
	lbl.double_sided = false
	lbl.shaded = true
	lbl.alpha_cut = Label3D.ALPHA_CUT_OPAQUE_PREPASS
	lbl.visibility_range_end = vis_range
	lbl.visibility_range_end_margin = 8.0
	lbl.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	lbl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lbl.transform = Transform3D(Basis(Vector3.UP.cross(n3), Vector3.UP, n3), Vector3(p.x, y, p.y) + n3 * 0.13)
	ctx.signs.add_child(lbl)
	return w


static func _panel_mat(ctx: Dictionary, c: Color) -> Material:
	if not ctx.panel_mats.has(c):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = c
		mat.roughness = 0.6
		ctx.panel_mats[c] = mat
	return ctx.panel_mats[c]


## Coloured band just under the roof line, around the whole building.
static func _band(ctx: Dictionary, b: Dictionary, mat: Material) -> void:
	var fp: PackedVector2Array = b.footprint
	var roof := _roof_y(b)
	var mb := _chunk(ctx, b.center)
	var ccw := BuildingBuilder._signed_area(fp) > 0.0
	for i in fp.size():
		var a := fp[i]
		var c := fp[(i + 1) % fp.size()]
		if a.distance_to(c) < 0.05:
			continue
		var d := (c - a).normalized()
		var n2 := Vector2(d.y, -d.x) if ccw else Vector2(-d.y, d.x)
		var a2 := a + n2 * 0.04 - d * 0.04
		var c2 := c + n2 * 0.04 + d * 0.04
		mb.add_quad(mat, Vector3(a2.x, roof - 0.35, a2.y), Vector3(c2.x, roof - 0.35, c2.y),
			Vector3(c2.x, roof - 1.0, c2.y), Vector3(a2.x, roof - 1.0, a2.y), Vector3(n2.x, 0, n2.y))


static func _door(ctx: Dictionary, b: Dictionary, p: Vector2, w: float, h: float, mat: Material) -> void:
	var f: Dictionary = b.front
	var g := _ground(ctx, p)
	h = minf(h, _roof_y(b) - g - 0.6)
	var q: Vector2 = p + f.normal * 0.04
	_box(_chunk(ctx, p), mat, Vector3(q.x, g - 0.3, q.y), Vector3(w, h + 0.3, 0.08), _right(f.normal), false)


static func _right(normal: Vector2) -> Vector2:
	return Vector2(normal.y, -normal.x)   # matches a Label3D facing `normal`


static func _roof_y(b: Dictionary) -> float:
	return b.top_ground + b.height


static func _ground(ctx: Dictionary, p: Vector2) -> float:
	return ctx.map.height_at(p.x, p.y)


## Footprint size along `axis` and across it.
static func _extent(fp: PackedVector2Array, axis: Vector2) -> Vector2:
	var across := Vector2(-axis.y, axis.x)
	var lo := Vector2(INF, INF)
	var hi := -lo
	for p in fp:
		var q := Vector2(p.dot(axis), p.dot(across))
		lo = lo.min(q)
		hi = hi.max(q)
	return hi - lo


static func _chunk(ctx: Dictionary, p: Vector2) -> MeshBuilder:
	var key := Vector2i(floori(p.x / CHUNK), floori(p.y / CHUNK))
	if not ctx.chunks.has(key):
		var mb := MeshBuilder.new()
		mb.planar_uv = ctx.planar
		ctx.chunks[key] = mb
	return ctx.chunks[key]


## Box standing on `base` (centre of its bottom face); size.x runs along `right`.
static func _box(mb: MeshBuilder, mat: Material, base: Vector3, size: Vector3, right: Vector2, collide: bool) -> void:
	var r := Vector3(right.x, 0, right.y) * size.x * 0.5
	var f := Vector3(-right.y, 0, right.x) * size.z * 0.5
	var up := Vector3.UP * size.y
	var c := [base - r - f, base + r - f, base + r + f, base - r + f]
	mb.add_quad(mat, c[0] + up, c[1] + up, c[2] + up, c[3] + up, Vector3.UP,
		Vector2(0, 0), Vector2(size.x, 0), Vector2(size.x, size.z), Vector2(0, size.z), collide)
	mb.add_quad(mat, c[0], c[1], c[2], c[3], Vector3.DOWN,
		Vector2(0, 0), Vector2(size.x, 0), Vector2(size.x, size.z), Vector2(0, size.z), collide)
	for i in 4:
		var a: Vector3 = c[i]
		var b: Vector3 = c[(i + 1) % 4]
		var n := (a + b) * 0.5 - base
		n.y = 0.0
		var l := a.distance_to(b)
		mb.add_quad(mat, a + up, b + up, b, a, n.normalized(),
			Vector2(0, 0), Vector2(l, 0), Vector2(l, size.y), Vector2(0, size.y), collide)


## Tapered prism (seg sides) from radius r0 at `base` to r1 at base + h.
static func _prism(mb: MeshBuilder, mat: Material, base: Vector3, r0: float, r1: float, h: float, seg: int,
		rot: float, collide: bool) -> void:
	var top := base + Vector3.UP * h
	for i in seg:
		var a0 := rot + TAU * i / seg
		var a1 := rot + TAU * (i + 1) / seg
		var d0 := Vector3(cos(a0), 0, sin(a0))
		var d1 := Vector3(cos(a1), 0, sin(a1))
		var n := (d0 + d1).normalized()
		n = (n * h + Vector3.UP * (r0 - r1)).normalized()
		mb.add_quad(mat, top + d0 * r1, top + d1 * r1, base + d1 * r0, base + d0 * r0, n,
			Vector2(0, 0), Vector2(1, 0), Vector2(1, h), Vector2(0, h), collide)
		if r1 > 0.0:
			mb.add_tri(mat, top, top + d0 * r1, top + d1 * r1, Vector3.UP)


static func _flat_poly(mb: MeshBuilder, mat: Material, poly: PackedVector2Array, y: float, collide: bool) -> void:
	var tri := Geometry2D.triangulate_polygon(poly)
	for k in range(0, tri.size(), 3):
		var p0 := poly[tri[k]]
		var p1 := poly[tri[k + 1]]
		var p2 := poly[tri[k + 2]]
		mb.add_tri(mat, Vector3(p0.x, y, p0.y), Vector3(p1.x, y, p1.y), Vector3(p2.x, y, p2.y), Vector3.UP,
			p0, p1, p2, collide)


## Lays a polygon on the terrain `lift` metres above it. The polygon is clipped against the
## terrain triangles, so it follows the ground exactly and never clips into it.
static func _drape(ctx: Dictionary, mat: Material, poly: PackedVector2Array, lift: float) -> void:
	var map: MapData = ctx.map
	var lo := Vector2(INF, INF)
	var hi := -lo
	var centre := Vector2.ZERO
	for p in poly:
		lo = lo.min(p)
		hi = hi.max(p)
		centre += p
	var mb := _chunk(ctx, centre / poly.size())
	var s := map.step
	var c0 := clampi(floori((lo.x - map.origin.x) / s), 0, map.cols - 2)
	var c1 := clampi(floori((hi.x - map.origin.x) / s), 0, map.cols - 2)
	var r0 := clampi(floori((lo.y - map.origin.y) / s), 0, map.rows - 2)
	var r1 := clampi(floori((hi.y - map.origin.y) / s), 0, map.rows - 2)
	for r in range(r0, r1 + 1):
		for c in range(c0, c1 + 1):
			var p00 := map.origin + Vector2(c, r) * s
			var p10 := p00 + Vector2(s, 0)
			var p11 := p00 + Vector2(s, s)
			var p01 := p00 + Vector2(0, s)
			for tri in [PackedVector2Array([p00, p10, p11]), PackedVector2Array([p00, p11, p01])]:
				for piece in Geometry2D.intersect_polygons(tri, poly):
					var idx := Geometry2D.triangulate_polygon(piece)
					for k in range(0, idx.size(), 3):
						var a: Vector2 = piece[idx[k]]
						var b: Vector2 = piece[idx[k + 1]]
						var d: Vector2 = piece[idx[k + 2]]
						mb.add_tri(mat, _on_ground(map, a, lift), _on_ground(map, b, lift), _on_ground(map, d, lift),
							Vector3.UP, a, b, d, false,
							map.normal_at(a.x, a.y), map.normal_at(b.x, b.y), map.normal_at(d.x, d.y))


static func _drape_line(ctx: Dictionary, mat: Material, a: Vector2, b: Vector2, width: float, lift: float) -> void:
	var len := a.distance_to(b)
	if len < 0.01:
		return
	var d := (b - a) / len
	var n := Vector2(-d.y, d.x) * width * 0.5
	var pieces := maxi(1, ceili(len / 6.0))
	for k in pieces:
		var p0 := a.lerp(b, float(k) / pieces)
		var p1 := a.lerp(b, float(k + 1) / pieces)
		_drape(ctx, mat, PackedVector2Array([p0 - n, p1 - n, p1 + n, p0 + n]), lift)


static func _on_ground(map: MapData, p: Vector2, lift: float) -> Vector3:
	return Vector3(p.x, map.height_at(p.x, p.y) + lift, p.y)
