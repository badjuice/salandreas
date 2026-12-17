class_name AirportBuilder
extends RefCounted
## The airport from OpenStreetMap (tools/osm_ground.py levels the ground under it): the
## runway, taxiways and apron draped on the terrain, with ICAO markings - threshold "piano
## keys", the runway numbers, touchdown zone and aiming point bars, the dashed centre line and
## edge stripes on the runway; yellow centre lines, holding points and stand lead-in lines on
## the taxiways and apron - plus edge lights (white along the runway, green across its ends,
## blue along the taxiways) and an orange-and-white windsock by each end.
## All visual: the terrain under it is the collision (LocationInfo marks it paved for grip).

const RUNWAY_LIFT := 0.08
const TAXIWAY_LIFT := 0.07
const APRON_LIFT := 0.06
const PAINT := 0.015            # paint above its pavement
const ALONG := 4.0              # m between rows of pavement vertices (the ground is level across)
const STRIPE := 1.8             # threshold / touchdown stripe width
const EDGE_LIGHT_STEP := 60.0
const TAXI_LIGHT_STEP := 30.0


static func build(map: MapData, mats: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "Airport"
	var ap := map.airport
	if ap.is_empty():
		return root
	var mb := MeshBuilder.new()
	mb.planar_uv = {mats.runway: true, mats.apron: true, mats.taxiway: true}
	var lights := {"white": PackedVector3Array(), "green": PackedVector3Array(), "blue": PackedVector3Array()}
	for a in ap.aprons:
		_apron(map, mb, mats.apron, a)
	for t in ap.taxiways:
		_ribbon(map, mb, mats.taxiway, t.line, t.width, TAXIWAY_LIFT, 2.0)
		for p in t.line:
			_disc(map, mb, mats.taxiway, p, t.width * 0.5, TAXIWAY_LIFT)
	for r in ap.runways:
		_ribbon(map, mb, mats.runway, r.line, r.width, RUNWAY_LIFT, ALONG)
		_runway_marks(map, mb, mats, r, lights, root)
	for t in ap.taxiways:
		_taxi_marks(map, mb, mats, t, ap.runways, lights)
	for h in ap.holding:
		_holding(map, mb, mats.paint_yellow, h, ap)
	for s in ap.stands:
		_stand(map, mb, mats.paint_yellow, s)
	var mi := MeshInstance3D.new()
	mi.name = "Pavement"
	mi.mesh = mb.commit()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	for col in lights:
		if not (lights[col] as PackedVector3Array).is_empty():
			root.add_child(_lights(lights[col], mats["light_" + col], col))
	return root


# --------------------------------------------------------------------- pavement --

static func _p3(map: MapData, p: Vector2, lift: float) -> Vector3:
	return Vector3(p.x, map.height_at(p.x, p.y) + lift, p.y)


## Points every `step` metres along a polyline, with their unit tangents.
static func _sample(line: PackedVector2Array, step: float) -> Array:
	var pts := PackedVector2Array()
	var tans := PackedVector2Array()
	for i in line.size() - 1:
		var a := line[i]
		var b := line[i + 1]
		var n := maxi(1, ceili(a.distance_to(b) / step))
		var t := (b - a).normalized()
		for k in n:
			pts.append(a.lerp(b, float(k) / n))
			tans.append(t)
	pts.append(line[-1])
	tans.append((line[-1] - line[-2]).normalized() if line.size() > 1 else Vector2.RIGHT)
	return [pts, tans]


static func _ribbon(map: MapData, mb: MeshBuilder, mat: Material, line: PackedVector2Array, width: float,
		lift: float, step: float, offset := 0.0) -> void:
	if line.size() < 2:
		return
	var s: Array = _sample(line, step)
	var pts: PackedVector2Array = s[0]
	var tans: PackedVector2Array = s[1]
	var across := maxi(1, ceili(width / 6.0))
	var prev := PackedVector3Array()
	for i in pts.size():
		var t := tans[i]
		if i > 0 and i < pts.size() - 1:
			t = (tans[i - 1] + tans[i]).normalized()
		var left := Vector2(-t.y, t.x)
		var row := PackedVector3Array()
		for k in across + 1:
			row.append(_p3(map, pts[i] + left * (offset - width * 0.5 + width * k / across), lift))
		if i > 0:
			for k in across:
				mb.add_quad(mat, prev[k], prev[k + 1], row[k + 1], row[k], Vector3.UP)
		prev = row


static func _disc(map: MapData, mb: MeshBuilder, mat: Material, c: Vector2, r: float, lift: float) -> void:
	const SEG := 16
	var mid := _p3(map, c, lift)
	for s in SEG:
		var a := c + Vector2.from_angle(TAU * s / SEG) * r
		var b := c + Vector2.from_angle(TAU * (s + 1) / SEG) * r
		mb.add_tri(mat, mid, _p3(map, a, lift), _p3(map, b, lift), Vector3.UP)


## The apron lies on one plane (osm_ground.py levels it so): a flat triangulation fits it.
static func _apron(map: MapData, mb: MeshBuilder, mat: Material, poly: PackedVector2Array) -> void:
	var pts := poly
	if pts.size() > 1 and pts[0].is_equal_approx(pts[-1]):
		pts = pts.slice(0, pts.size() - 1)
	var tri := Geometry2D.triangulate_polygon(pts)
	for i in range(0, tri.size(), 3):
		mb.add_tri(mat, _p3(map, pts[tri[i]], APRON_LIFT), _p3(map, pts[tri[i + 1]], APRON_LIFT),
			_p3(map, pts[tri[i + 2]], APRON_LIFT), Vector3.UP)


# ---------------------------------------------------------------------- markings --

## A painted rectangle on the ground: centre c, along direction d (unit), length l, width w.
static func _paint(map: MapData, mb: MeshBuilder, mat: Material, c: Vector2, d: Vector2, l: float, w: float, lift: float) -> void:
	var left := Vector2(-d.y, d.x)
	var n := maxi(1, ceili(l / ALONG))
	var prev_a := Vector3.ZERO
	var prev_b := Vector3.ZERO
	for k in n + 1:
		var p := c + d * (-l * 0.5 + l * k / n)
		var a := _p3(map, p - left * w * 0.5, lift)
		var b := _p3(map, p + left * w * 0.5, lift)
		if k > 0:
			mb.add_quad(mat, prev_a, prev_b, b, a, Vector3.UP)
		prev_a = a
		prev_b = b


static func _runway_marks(map: MapData, mb: MeshBuilder, mats: Dictionary, r: Dictionary, lights: Dictionary, root: Node3D) -> void:
	var line: PackedVector2Array = r.line
	var w: float = r.width
	var lift := RUNWAY_LIFT + PAINT
	var white: Material = mats.paint_white
	var total := 0.0
	for i in line.size() - 1:
		total += line[i].distance_to(line[i + 1])
	# the runway's numbers by its direction: "01/19" -> the end you land on heading 010° is the south one
	var nums := (r.ref as String).split("/")
	for end in 2:
		var p0 := line[0] if end == 0 else line[-1]
		var into := ((line[1] - line[0]) if end == 0 else (line[-2] - line[-1])).normalized()
		var left := Vector2(-into.y, into.x)
		var at := func(s: float, off: float) -> Vector2: return p0 + into * s + left * off
		# threshold: piano keys (12 stripes for 45 m), 30 m long, from 6 m in
		var keys := 6 if w >= 45.0 else (4 if w >= 30.0 else 3)
		for side in [-1.0, 1.0]:
			for i in keys:
				_paint(map, mb, white, at.call(21.0, side * (2.7 + i * 3.6)), into, 30.0, STRIPE, lift)
		# runway number, 9 m tall, 12 m past the piano keys, read from the approach
		var bearing := fposmod(rad_to_deg(atan2(into.x, -into.y)), 360.0)
		var num := _designator(nums, bearing)
		_number(map, mb, white, num, at.call(48.0, 0.0), into, 9.0, lift)
		# touchdown zone bars and the aiming point (two big blocks at 400 m)
		for z in [[150.0, 3], [300.0, 3], [600.0, 2], [750.0, 1], [900.0, 1]]:
			if z[0] + 22.5 > total * 0.5:
				break
			for side in [-1.0, 1.0]:
				for i in z[1]:
					_paint(map, mb, white, at.call(z[0] + 11.25, side * (9.9 + i * 3.3)), into, 22.5, STRIPE, lift)
		if 445.0 < total * 0.5:
			for side in [-1.0, 1.0]:
				_paint(map, mb, white, at.call(422.5, side * 12.0), into, 45.0, 6.0, lift)
		# green threshold lights across the end
		var k := -w * 0.5
		while k <= w * 0.5 + 0.01:
			var q: Vector2 = at.call(-1.0, k)
			lights.green.append(Vector3(q.x, map.height_at(q.x, q.y), q.y))
			k += 3.0
		# windsock off the left edge, 300 m in
		var ws: Vector2 = at.call(300.0, -(w * 0.5 + 60.0))
		root.add_child(_windsock(map, mats, ws, into.rotated(0.6)))
	# centre line: 30 m dashes, 20 m gaps, between the numbers
	var s := 70.0
	while s + 30.0 < total - 70.0:
		var mid := _at_dist(line, s + 15.0)
		_paint(map, mb, white, mid[0], mid[1], 30.0, 0.9, lift)
		s += 50.0
	# edge stripes and edge lights along both sides
	for side in [-1.0, 1.0]:
		_ribbon(map, mb, white, line, 0.9, lift, ALONG, side * (w * 0.5 - 0.6))
		var d := 0.0
		while d <= total:
			var p := _at_dist(line, d)
			var q: Vector2 = p[0] + Vector2(-p[1].y, p[1].x) * side * (w * 0.5 + 1.5)
			lights.white.append(Vector3(q.x, map.height_at(q.x, q.y), q.y))
			d += EDGE_LIGHT_STEP


## The runway number for a landing bearing: from the OSM ref when it has one ("01/19"), else
## the bearing's tens.
static func _designator(nums: PackedStringArray, bearing: float) -> String:
	var best := ""
	var best_d := INF
	for n in nums:
		var v := n.strip_edges().rstrip("LRC")
		if v.is_valid_int():
			var dd := absf(angle_difference(deg_to_rad(bearing), deg_to_rad(v.to_int() * 10.0)))
			if dd < best_d:
				best_d = dd
				best = v
	if best == "":
		best = "%02d" % (int(round(bearing / 10.0)) % 36 if int(round(bearing / 10.0)) % 36 != 0 else 36)
	return best.pad_zeros(2)


## Point and tangent at distance s along a polyline.
static func _at_dist(line: PackedVector2Array, s: float) -> Array:
	for i in line.size() - 1:
		var l := line[i].distance_to(line[i + 1])
		if s <= l or i == line.size() - 2:
			var d := (line[i + 1] - line[i]).normalized()
			return [line[i] + d * clampf(s, 0.0, l), d]
		s -= l
	return [line[0], Vector2.RIGHT]


# stroke digits in a 2 x 3 box (x right, y up from the base line), runway-number style
const DIGITS := {
	"0": [[[0, 0], [2, 0], [2, 3], [0, 3], [0, 0]]],
	"1": [[[1, 0], [1, 3], [0.4, 2.4]]],
	"2": [[[0, 3], [2, 3], [2, 1.5], [0, 1.5], [0, 0], [2, 0]]],
	"3": [[[0, 3], [2, 3], [2, 0], [0, 0]], [[0.4, 1.5], [2, 1.5]]],
	"4": [[[0, 3], [0, 1.4], [2, 1.4]], [[1.5, 2.2], [1.5, 0]]],
	"5": [[[2, 3], [0, 3], [0, 1.5], [2, 1.5], [2, 0], [0, 0]]],
	"6": [[[2, 3], [0, 3], [0, 0], [2, 0], [2, 1.5], [0, 1.5]]],
	"7": [[[0, 3], [2, 3], [0.8, 0]]],
	"8": [[[0, 0], [2, 0], [2, 3], [0, 3], [0, 0]], [[0, 1.5], [2, 1.5]]],
	"9": [[[2, 1.5], [0, 1.5], [0, 3], [2, 3], [2, 0], [0, 0]]],
}


## Painted number: its base line centred on `base`, reading for someone travelling along `up`.
static func _number(map: MapData, mb: MeshBuilder, mat: Material, text: String, base: Vector2, up: Vector2,
		height: float, lift: float) -> void:
	var u := height / 3.0              # box unit
	var stroke := u * 0.42
	var right := Vector2(-up.y, up.x)     # to the reader's right (north = -z)
	var gap := u * 0.9
	var total_w := text.length() * 2.0 * u + (text.length() - 1) * gap
	for ci in text.length():
		var strokes: Array = DIGITS.get(text[ci], [])
		var x0 := -total_w * 0.5 + ci * (2.0 * u + gap)
		for st in strokes:
			for i in st.size() - 1:
				var a: Vector2 = base + right * (x0 + st[i][0] * u) + up * st[i][1] * u
				var b: Vector2 = base + right * (x0 + st[i + 1][0] * u) + up * st[i + 1][1] * u
				var d := b - a
				var l := d.length()
				if l < 0.01:
					continue
				# extend by half a stroke so corners close
				_paint(map, mb, mat, (a + b) * 0.5, d / l, l + stroke, stroke, lift)


static func _taxi_marks(map: MapData, mb: MeshBuilder, mats: Dictionary, t: Dictionary, runways: Array, lights: Dictionary) -> void:
	var line: PackedVector2Array = t.line
	var w: float = t.width
	var s: Array = _sample(line, 2.0)
	var pts: PackedVector2Array = s[0]
	# yellow centre line, stopping at the runway edge (runway paint takes over there)
	var run := PackedVector2Array()
	for p in pts:
		if _on_runway(p, runways, 1.0):
			if run.size() >= 2:
				_ribbon(map, mb, mats.paint_yellow, run, 0.3, TAXIWAY_LIFT + PAINT, 2.0)
			run = PackedVector2Array()
		else:
			run.append(p)
	if run.size() >= 2:
		_ribbon(map, mb, mats.paint_yellow, run, 0.3, TAXIWAY_LIFT + PAINT, 2.0)
	# blue edge lights, not out on the runway or its strip
	var total := 0.0
	for i in line.size() - 1:
		total += line[i].distance_to(line[i + 1])
	var d := 0.0
	while d <= total:
		var p := _at_dist(line, d)
		for side in [-1.0, 1.0]:
			var q: Vector2 = p[0] + Vector2(-p[1].y, p[1].x) * side * (w * 0.5 + 1.0)
			if not _on_runway(q, runways, 8.0):
				lights.blue.append(Vector3(q.x, map.height_at(q.x, q.y), q.y))
		d += TAXI_LIGHT_STEP


static func _on_runway(p: Vector2, runways: Array, margin: float) -> bool:
	for r in runways:
		var line: PackedVector2Array = r.line
		for i in line.size() - 1:
			if Geometry2D.get_closest_point_to_segment(p, line[i], line[i + 1]).distance_to(p) < r.width * 0.5 + margin:
				return true
	return false


## Runway holding point (pattern A): two solid lines on the taxiway side, two dashed lines on
## the runway side, across the whole taxiway.
static func _holding(map: MapData, mb: MeshBuilder, mat: Material, h: Dictionary, ap: Dictionary) -> void:
	var p: Vector2 = h.pos
	var d: Vector2 = h.dir
	# which way is the runway
	var best := INF
	for r in ap.runways:
		var line: PackedVector2Array = r.line
		for i in line.size() - 1:
			best = minf(best, Geometry2D.get_closest_point_to_segment(p + d * 10.0, line[i], line[i + 1]).distance_to(p + d * 10.0))
	var far := INF
	for r in ap.runways:
		var line: PackedVector2Array = r.line
		for i in line.size() - 1:
			far = minf(far, Geometry2D.get_closest_point_to_segment(p - d * 10.0, line[i], line[i + 1]).distance_to(p - d * 10.0))
	if far < best:
		d = -d
	var w := 0.0
	for t in ap.taxiways:
		var line: PackedVector2Array = t.line
		for i in line.size() - 1:
			if Geometry2D.get_closest_point_to_segment(p, line[i], line[i + 1]).distance_to(p) < 2.0:
				w = maxf(w, t.width)
	if w <= 0.0:
		w = 23.0
	var across := Vector2(-d.y, d.x)
	var lift := TAXIWAY_LIFT + PAINT * 2.0
	for k in 2:     # solid, on the taxiway side
		_paint(map, mb, mat, p - d * (0.45 + k * 0.6), across, w, 0.3, lift)
	for k in 2:     # dashed, runway side: 1 m dashes, 1 m gaps
		var x := -w * 0.5 + 0.5
		while x < w * 0.5:
			_paint(map, mb, mat, p + d * (0.45 + k * 0.6) + across * x, across, 1.0, 0.3, lift)
			x += 2.0


## Stand: the yellow lead-in line, a stop bar across its end and the stand number.
static func _stand(map: MapData, mb: MeshBuilder, mat: Material, s: Dictionary) -> void:
	var line: PackedVector2Array = s.line
	if line.size() < 2:
		return
	var lift := APRON_LIFT + PAINT * 2.0
	_ribbon(map, mb, mat, line, 0.3, lift, 2.0)
	var d := (line[-1] - line[-2]).normalized()
	_paint(map, mb, mat, line[-1], Vector2(-d.y, d.x), 6.0, 0.5, lift)
	if (s.ref as String).is_valid_int():
		# the number by the stop bar, read by the pilot taxiing in
		_number(map, mb, mat, s.ref, line[-1] + d * 3.0 + Vector2(-d.y, d.x) * 6.0, d, 2.4, lift)


# ------------------------------------------------------------------------ lights --

static func _lights(pts: PackedVector3Array, glass: Material, col: String) -> MultiMeshInstance3D:
	# a short yellow stalk with a glowing cap
	var mb := MeshBuilder.new()
	var stalk := StandardMaterial3D.new()
	stalk.albedo_color = Color(0.85, 0.7, 0.15)
	const SEG := 6
	for s in SEG:
		var a := Vector2.from_angle(TAU * s / SEG) * 0.05
		var b := Vector2.from_angle(TAU * (s + 1) / SEG) * 0.05
		var n := Vector3(cos(TAU * (s + 0.5) / SEG), 0, sin(TAU * (s + 0.5) / SEG))
		mb.add_quad(stalk, Vector3(a.x, 0, a.y), Vector3(b.x, 0, b.y), Vector3(b.x, 0.28, b.y), Vector3(a.x, 0.28, a.y), n)
		var c := Vector2.from_angle(TAU * s / SEG) * 0.09
		var e := Vector2.from_angle(TAU * (s + 1) / SEG) * 0.09
		mb.add_quad(glass, Vector3(c.x, 0.28, c.y), Vector3(e.x, 0.28, e.y), Vector3(e.x, 0.4, e.y), Vector3(c.x, 0.4, c.y), n)
		mb.add_tri(glass, Vector3(0, 0.4, 0), Vector3(c.x, 0.4, c.y), Vector3(e.x, 0.4, e.y), Vector3.UP)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mb.commit()
	mm.instance_count = pts.size()
	for i in pts.size():
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, pts[i]))
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Lights_" + col
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = 900.0
	return mmi


# ---------------------------------------------------------------------- windsock --

## A 6 m mast with a frame ring and an orange-and-white striped sock, blowing along `wind`.
static func _windsock(map: MapData, mats: Dictionary, at: Vector2, wind: Vector2) -> Node3D:
	var mb := MeshBuilder.new()
	var mast: Material = mats.get("metal", mats.paint_white)
	const SEG := 10
	var h := 6.0
	for s in SEG:
		var a := Vector2.from_angle(TAU * s / SEG) * 0.07
		var b := Vector2.from_angle(TAU * (s + 1) / SEG) * 0.07
		var n := Vector3(cos(TAU * (s + 0.5) / SEG), 0, sin(TAU * (s + 0.5) / SEG))
		mb.add_quad(mast, Vector3(a.x, 0, a.y), Vector3(b.x, 0, b.y), Vector3(b.x, h, b.y), Vector3(a.x, h, a.y), n)
	# the sock: five bands, tapering from 0.45 m to 0.18 m over 3.6 m, drooping a little
	var bands := 5
	for k in bands:
		var x0 := 0.15 + 3.6 * k / bands
		var x1 := 0.15 + 3.6 * (k + 1) / bands
		var r0 := lerpf(0.45, 0.18, float(k) / bands)
		var r1 := lerpf(0.45, 0.18, float(k + 1) / bands)
		var y0 := h - 0.35 - 0.06 * x0
		var y1 := h - 0.35 - 0.06 * x1
		var m: Material = mats.sock_orange if k % 2 == 0 else mats.paint_white
		for s in SEG:
			var t0 := TAU * s / SEG
			var t1 := TAU * (s + 1) / SEG
			var a := Vector3(x0, y0 + cos(t0) * r0, sin(t0) * r0)
			var b := Vector3(x0, y0 + cos(t1) * r0, sin(t1) * r0)
			var c := Vector3(x1, y1 + cos(t1) * r1, sin(t1) * r1)
			var d := Vector3(x1, y1 + cos(t0) * r1, sin(t0) * r1)
			var n := Vector3(0, cos((t0 + t1) * 0.5), sin((t0 + t1) * 0.5))
			mb.add_quad(m, a, b, c, d, n)
			mb.add_quad(m, a, d, c, b, -n)       # inside, seen down the open mouth
	var mi := MeshInstance3D.new()
	mi.name = "Windsock"
	mi.mesh = mb.commit()
	mi.position = Vector3(at.x, map.height_at(at.x, at.y), at.y)
	# the sock's +x points down the wind
	mi.rotation.y = -atan2(wind.y, wind.x)
	return mi
