class_name RoadBuilder
extends RefCounted
## Road ribbons draped on the terrain, plus raised sidewalks (with curbs) on roads flagged
## for them. Roads use a world-space (triplanar) material, so overlapping pieces at junctions
## show identical texels and don't visibly z-fight.

const ROAD_LIFT := 0.06       # road surface above terrain
const CURB_HEIGHT := 0.15     # sidewalk top above road surface
const SAMPLE_STEP := 1.5      # along-road vertex spacing (m)
const ACROSS_STEP := 2.0      # max across-road vertex spacing (m)
const BEVEL := 0.8            # horizontal run of the invisible collision ramp at curbs (about 15°)
const JUNCTION_CLEAR := 0.3   # sidewalks stop this far before another road's surface
const DISC_BEND := 6.0       # degrees of bend at a road point before it gets a round patch
const PAINT_LIFT := 0.012     # road paint above the road surface
const LINE_W := 0.12          # centre and lane lines
const EDGE_W := 0.15          # edge lines (main roads)
const EDGE_IN := 0.35         # edge line this far in from the road edge
const PAINT_CLEAR := 1.0      # no paint within this of another road's surface (the junction)
const ARROW_EVERY := 50.0     # one-way arrows
const GAP_FILL := 4.0         # a strip of ground this narrow (beyond the sidewalk) between two
                              # roads is paved over instead of left as bare sand


static func build(map: MapData, mats: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "Roads"
	var chunks := {}   # Vector2i -> MeshBuilder
	var ends := {}     # road end points (rounded to 2 m cells, with neighbours): a T junction
	for road in map.roads:
		for q: Vector3 in [road.points[0], road.points[-1]]:
			var c := _end_key(Vector2(q.x, q.z))
			for dx in range(-1, 2):
				for dz in range(-1, 2):
					ends[c + Vector2i(dx, dz)] = true
	for road in map.roads:
		var line := _resample(map, road.points)
		if line.size() < 2:
			continue
		var mid: Vector2 = line[line.size() / 2]
		var key := Vector2i(floori(mid.x / 128.0), floori(mid.y / 128.0))
		if not chunks.has(key):
			chunks[key] = MeshBuilder.new()
			chunks[key].planar_uv = {mats.road: true, mats.sidewalk: true}
			if mats.has("sidewalk_cobble"):
				chunks[key].planar_uv[mats.sidewalk_cobble] = true
			for vm in mats.get("sidewalk_variants", []):
				chunks[key].planar_uv[vm] = true
		var mb: MeshBuilder = chunks[key]
		_ribbon(map, mb, mats.road, line, road.width)
		# round patches only where the ribbon leaves a gap: the ends (junctions, dead ends), bends
		# sharper than a few degrees (the outside corner), and where another road ends on this one
		var pts: PackedVector3Array = road.points
		for i in pts.size():
			var p := Vector2(pts[i].x, pts[i].z)
			var need := i == 0 or i == pts.size() - 1 or ends.has(_end_key(p))
			if not need:
				var d0 := p - Vector2(pts[i - 1].x, pts[i - 1].z)
				var d1 := Vector2(pts[i + 1].x, pts[i + 1].z) - p
				need = d0.length() > 0.01 and d1.length() > 0.01 and absf(d0.angle_to(d1)) > deg_to_rad(DISC_BEND)
			if need:
				_disc(map, mb, mats.road, p, road.width * 0.5)
		# roads without sidewalks still pave a narrow strip left between them and another road
		for side in [-1.0, 1.0]:
			_sidewalk(map, mb, mats, road, line, side)
		if mats.has("paint_white"):
			_paint(map, mb, mats.paint_white, road, line)
	var sidewalk_collision := MeshBuilder.new()
	for key in chunks:
		var mb: MeshBuilder = chunks[key]
		var mi := MeshInstance3D.new()
		mi.name = "Roads_%d_%d" % [key.x, key.y]
		mi.mesh = mb.commit()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)
		sidewalk_collision.collision_faces.append_array(mb.collision_faces)
	var body := sidewalk_collision.make_collision_body("SidewalkCollision")
	if body:
		root.add_child(body)
	return root


static func _end_key(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / 2.0), floori(p.y / 2.0))


static func _resample(map: MapData, pts: PackedVector3Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in pts.size() - 1:
		var a := Vector2(pts[i].x, pts[i].z)
		var b := Vector2(pts[i + 1].x, pts[i + 1].z)
		var n := maxi(1, ceili(a.distance_to(b) / SAMPLE_STEP))
		for k in n:
			out.append(a.lerp(b, float(k) / n))
	out.append(Vector2(pts[-1].x, pts[-1].z))
	return out


static func _tangent(line: PackedVector2Array, i: int) -> Vector2:
	var a := line[maxi(i - 1, 0)]
	var b := line[mini(i + 1, line.size() - 1)]
	var t := (b - a)
	return t.normalized() if t.length() > 1e-4 else Vector2.RIGHT


static func _p3(map: MapData, p: Vector2, lift: float) -> Vector3:
	return Vector3(p.x, map.height_at(p.x, p.y) + lift, p.y)


static func _ribbon(map: MapData, mb: MeshBuilder, mat: Material, line: PackedVector2Array, width: float) -> void:
	var n_across := maxi(1, ceili(width / ACROSS_STEP))
	var prev := PackedVector3Array()
	var prev_n := PackedVector3Array()
	for i in line.size():
		var t := _tangent(line, i)
		var left := Vector2(-t.y, t.x)
		var row := PackedVector3Array()
		var row_n := PackedVector3Array()
		for k in n_across + 1:
			var p := line[i] + left * (-width * 0.5 + width * k / n_across)
			row.append(_p3(map, p, ROAD_LIFT))
			row_n.append(map.normal_at(p.x, p.y))
		if i > 0:
			for k in n_across:
				mb.add_tri(mat, prev[k], prev[k + 1], row[k + 1], Vector3.UP,
					Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, false, prev_n[k], prev_n[k + 1], row_n[k + 1])
				mb.add_tri(mat, prev[k], row[k + 1], row[k], Vector3.UP,
					Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, false, prev_n[k], row_n[k + 1], row_n[k])
		prev = row
		prev_n = row_n


## Round patch at polyline vertices: fills junction gaps and the outside of sharp corners.
static func _disc(map: MapData, mb: MeshBuilder, mat: Material, c: Vector2, r: float) -> void:
	var SEG := 14 if r > 4.0 else 10
	var rings := [0.0, r] if r < 3.0 else [0.0, r * 0.5, r]
	var pts := []
	for ring in rings:
		var row := []
		for s in SEG:
			var a := TAU * s / SEG
			var p: Vector2 = c + Vector2(cos(a), sin(a)) * ring
			row.append(_p3(map, p, ROAD_LIFT))
		pts.append(row)
	for ri in range(1, rings.size()):
		for s in SEG:
			var s2 := (s + 1) % SEG
			mb.add_tri(mat, pts[ri - 1][s], pts[ri][s], pts[ri][s2], Vector3.UP)
			if ri > 1:
				mb.add_tri(mat, pts[ri - 1][s], pts[ri][s2], pts[ri - 1][s2], Vector3.UP)


static func _sidewalk(map: MapData, mb: MeshBuilder, mats: Dictionary, road: Dictionary,
		line: PackedVector2Array, side: float) -> void:
	var w_in: float = road.width * 0.5
	var has_sw: bool = road.sidewalk
	var w_out: float = w_in + (road.sidewalk_width if has_sw else 0.0)
	# calçada portuguesa on the main streets and the busy ones, cobbles elsewhere
	var swm: Material = mats.sidewalk
	if not has_sw:
		swm = mats.get("sidewalk_cobble", mats.sidewalk)
	elif mats.has("sidewalk_cobble") and road["class"] != "major" and float(road.get("building_density", 0.0)) < 18.0:
		swm = mats.sidewalk_cobble
	elif road["class"] != "major" and not mats.get("sidewalk_variants", []).is_empty():
		# the busy side streets get the other calçada patterns, one per street (by name)
		var vs: Array = mats.sidewalk_variants
		var h := absi(String(road.get("name", str(road.points[0]))).hash())
		if h % (vs.size() + 1) != 0:          # some keep the classic wave
			swm = vs[h % vs.size()]
	# decide which samples keep a sidewalk (not where another road's surface is), and how wide:
	# where another road runs close by (parallel, or meeting at a narrow angle) the sidewalk
	# reaches across to it (half way when that road has its own sidewalk), so no strip of bare
	# ground is left between them
	var keep := []
	var filled := []        # paved across to another road: cobbled, so the two never clash
	var widths := PackedFloat32Array()
	var sw: float = road.sidewalk_width if has_sw else 0.0
	var reach := sw + (GAP_FILL if has_sw else GAP_FILL * 0.6)
	for i in line.size():
		var t := _tangent(line, i)
		var dir := Vector2(-t.y, t.x) * side
		var inner := line[i] + dir * w_in
		# a real overlap is a junction; a graze (the round end of a side road meeting this one
		# at a T just reaching our far edge) is not: the sidewalk carries on past it
		var ci := map.road_clearance(inner, false, road.id)
		if ci <= -0.3:
			keep.append(false)
			filled.append(false)
			widths.append(w_out)
			continue
		# march outwards (sphere tracing on the clearance) to the next road's surface
		var d := 0.0 if ci > 0.03 else 0.6
		var hit := -1
		while d < reach:
			var q := inner + dir * d
			var c := map.road_clearance(q, false, road.id)
			if c <= 0.02:
				hit = map.nearest_road(q, road.id)
				break
			d += maxf(c, 0.2)
		var w := w_out
		if hit >= 0:
			# half way when the other road paves its side too (all roads do now)
			w = w_in + d * 0.5
		keep.append(w - w_in > 0.08 and (has_sw or hit >= 0))
		filled.append(hit >= 0)
		widths.append(w)
		# along a plaza the plaza keeps the calçada and the sidewalk is cobbled, so two
		# calçada patterns never meet
		if swm != mats.get("sidewalk_cobble", swm) and not map.area_at(line[i] + dir * (w_out + 2.0), ["plaza"]).is_empty():
			swm = mats.sidewalk_cobble
	var i := 0
	while i < line.size():
		if not keep[i]:
			i += 1
			continue
		var j := i
		while j + 1 < line.size() and keep[j + 1] and filled[j + 1] == filled[i]:
			j += 1
		# the paving switches material here: run on to the next sample so there is no gap
		var switch: bool = j + 1 < line.size() and keep[j + 1]
		if switch:
			j += 1
		if j > i:
			var m: Material = mats.get("sidewalk_cobble", swm) if filled[i] else swm
			_sidewalk_run(map, mb, mats, line, i, j, side, w_in, widths, m)
		i = j if switch else j + 1


static func _sidewalk_run(map: MapData, mb: MeshBuilder, mats: Dictionary, line: PackedVector2Array,
		i0: int, i1: int, side: float, w_in: float, widths: PackedFloat32Array, swm: Material) -> void:
	var top_lift := ROAD_LIFT + CURB_HEIGHT
	var prev := {}
	for i in range(i0, i1 + 1):
		var t := _tangent(line, i)
		var dir := Vector2(-t.y, t.x) * side   # points away from the road centre
		var in2 := line[i] + dir * w_in
		var out2 := line[i] + dir * widths[i]
		var cur := {
			"in_top": _p3(map, in2, top_lift),
			"in_low": _p3(map, in2, ROAD_LIFT - 0.02),
			"out_top": _p3(map, out2, top_lift),
			"out_low": _p3(map, out2, -0.3),
			"in_bevel": _p3(map, in2 - dir * BEVEL, ROAD_LIFT - 0.05),
			"out_bevel": _p3(map, out2 + dir * BEVEL, -0.05),
			"dir": Vector3(dir.x, 0, dir.y),
			"t": Vector3(t.x, 0, t.y),
		}
		if i == i0 or i == i1:
			var cap_n: Vector3 = -cur.t if i == i0 else cur.t
			mb.add_quad(mats.curb, cur.in_top, cur.out_top, cur.out_low, cur.in_low, cap_n)
			var off := Vector3(cap_n.x, 0, cap_n.z) * BEVEL * 1.5    # the ends of a run: gentler still
			var a: Vector3 = cur.in_bevel + off
			var b: Vector3 = cur.out_bevel + off
			mb.add_collision_quad(cur.in_top, cur.out_top, b, a)
		if not prev.is_empty():
			mb.add_quad(swm, prev.in_top, prev.out_top, cur.out_top, cur.in_top, Vector3.UP,
				Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, true)
			mb.add_quad(mats.curb, prev.in_low, prev.in_top, cur.in_top, cur.in_low, -cur.dir)
			mb.add_quad(mats.curb, prev.out_top, prev.out_low, cur.out_low, cur.out_top, cur.dir)
			mb.add_collision_quad(prev.in_bevel, prev.in_top, cur.in_top, cur.in_bevel)
			mb.add_collision_quad(prev.out_top, prev.out_bevel, cur.out_bevel, cur.out_top)
		prev = cur



# -------------------------------------------------------------------- paint --

## Road markings, Portuguese style (Cape Verde): white dashed centre line on two-way roads,
## edge lines on main roads, lane lines and arrows on one-way streets, zebra crossings.
## Only roads OSM says are asphalt get lines (the town's cobbled streets have none); crossings
## are painted wherever OSM has one.
static func _paint(map: MapData, mb: MeshBuilder, mat: Material, road: Dictionary, line: PackedVector2Array) -> void:
	var cum := PackedFloat32Array([0.0])
	for i in range(1, line.size()):
		cum.append(cum[i - 1] + line[i].distance_to(line[i - 1]))
	var total := cum[-1]
	var w: float = road.width
	var ow: int = road.get("oneway", 0)
	var major: bool = road["class"] == "major"
	if road.get("markings", false) and total > 6.0:
		var dash := 4.0 if major else 3.0
		var gap := 8.0 if major else 5.0
		if ow == 0 and not road.get("roundabout", false):
			_dashes(map, mb, mat, road, line, cum, 0.0, LINE_W, dash, gap)
		elif w >= 7.0:
			# two lanes one way: a lane line in the middle
			_dashes(map, mb, mat, road, line, cum, 0.0, LINE_W, dash, gap)
		if major or road.get("roundabout", false):
			for side in [-1.0, 1.0]:
				_dashes(map, mb, mat, road, line, cum, side * (w * 0.5 - EDGE_IN), EDGE_W, total, 0.0)
	if ow != 0 and road.get("markings", false):
		var lanes := [0.0] if w < 7.0 else [-w * 0.25, w * 0.25]
		var s := 10.0
		while s < total - 8.0:
			for off: float in lanes:
				_arrow(map, mb, mat, road, line, cum, s, off, ow)
			s += ARROW_EVERY
	for c: Vector2 in road.get("crossings", PackedVector2Array()):
		_zebra(map, mb, mat, road, line, cum, c)


## Point and tangent at distance s along the resampled line.
static func _along(line: PackedVector2Array, cum: PackedFloat32Array, s: float) -> Array:
	s = clampf(s, 0.0, cum[-1])
	var i := cum.bsearch(s)
	i = clampi(i, 1, line.size() - 1)
	var seg := maxf(cum[i] - cum[i - 1], 1e-4)
	var t := (line[i] - line[i - 1]) / seg
	return [line[i - 1] + t * (s - cum[i - 1]), t]


## Painted runs (dash, gap) of a line `off` metres left of the centre, skipping junctions.
static func _dashes(map: MapData, mb: MeshBuilder, mat: Material, road: Dictionary, line: PackedVector2Array,
		cum: PackedFloat32Array, off: float, width: float, dash: float, gap: float) -> void:
	var total := cum[-1]
	var s := 2.0
	while s < total - 2.0:
		var e := minf(s + dash, total - 2.0)
		_strip(map, mb, mat, road, line, cum, s, e, off, width)
		s = e + gap if gap > 0.0 else total


## A painted strip from s0 to s1, broken wherever it would lie on another road.
static func _strip(map: MapData, mb: MeshBuilder, mat: Material, road: Dictionary, line: PackedVector2Array,
		cum: PackedFloat32Array, s0: float, s1: float, off: float, width: float) -> void:
	var n := maxi(1, ceili((s1 - s0) / SAMPLE_STEP))
	var prev := []
	for k in n + 1:
		var s := lerpf(s0, s1, float(k) / n)
		var at := _along(line, cum, s)
		var t: Vector2 = at[1]
		var left := Vector2(-t.y, t.x)
		var c: Vector2 = at[0] + left * off
		if map.paint_blocked(c, road.id, t, PAINT_CLEAR):
			prev = []
			continue
		var a := _p3(map, c - left * width * 0.5, ROAD_LIFT + PAINT_LIFT)
		var b := _p3(map, c + left * width * 0.5, ROAD_LIFT + PAINT_LIFT)
		if not prev.is_empty():
			mb.add_quad(mat, prev[0], prev[1], b, a, Vector3.UP)
		prev = [a, b]


## A straight-ahead arrow at s, pointing the way traffic goes (dir: +1 along the points).
static func _arrow(map: MapData, mb: MeshBuilder, mat: Material, road: Dictionary, line: PackedVector2Array,
		cum: PackedFloat32Array, s: float, off: float, dir: int) -> void:
	var at := _along(line, cum, s)
	var f: Vector2 = (at[1] as Vector2) * float(dir)
	var left := Vector2(-f.y, f.x)
	var c: Vector2 = at[0] + Vector2(-(at[1] as Vector2).y, (at[1] as Vector2).x) * off
	if map.paint_blocked(c, road.id, at[1], PAINT_CLEAR + 2.0):
		return
	var y := map.height_at(c.x, c.y) + ROAD_LIFT + PAINT_LIFT
	var P := func(along: float, across: float) -> Vector3:
		var q := c + f * along + left * across
		return Vector3(q.x, maxf(y, map.height_at(q.x, q.y) + ROAD_LIFT + PAINT_LIFT), q.y)
	# shaft 3 m, head 1.4 m long and 1.1 m wide
	mb.add_quad(mat, P.call(-2.2, -0.13), P.call(-2.2, 0.13), P.call(0.8, 0.13), P.call(0.8, -0.13), Vector3.UP)
	mb.add_tri(mat, P.call(0.8, -0.55), P.call(0.8, 0.55), P.call(2.2, 0.0), Vector3.UP)


## Zebra crossing: bars along the road, across its whole width.
static func _zebra(map: MapData, mb: MeshBuilder, mat: Material, road: Dictionary, line: PackedVector2Array,
		cum: PackedFloat32Array, at_pos: Vector2) -> void:
	# nearest distance along the line
	var best := 0.0
	var best_d := INF
	for i in line.size():
		var d := line[i].distance_squared_to(at_pos)
		if d < best_d:
			best_d = d
			best = cum[i]
	var at := _along(line, cum, best)
	var t: Vector2 = at[1]
	var left := Vector2(-t.y, t.x)
	var half: float = road.width * 0.5 - 0.3
	var o := -half + 0.25
	while o <= half - 0.25:
		var c: Vector2 = at[0] + left * o
		var q := func(along: float, across: float) -> Vector3:
			return _p3(map, c + t * along + left * across, ROAD_LIFT + PAINT_LIFT)
		mb.add_quad(mat, q.call(-1.5, -0.25), q.call(-1.5, 0.25), q.call(1.5, 0.25), q.call(1.5, -0.25), Vector3.UP)
		o += 1.0
