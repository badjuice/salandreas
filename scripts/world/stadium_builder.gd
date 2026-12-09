class_name StadiumBuilder
extends RefCounted
## Estádio Marcelo Leitão, built around the real pitch:
##  - a 6-lane running track (tartan red, white lane lines) around the football pitch
##  - a grandstand along one long side: rows of seats in Cape Verde flag colours, aisles,
##    side stairs from the track, and the commentary booth on the very top (ladder at the back)
##  - under the stand: the players' entrance from outside (big doorway in the back), a
##    corridor to the tunnel that opens onto the pitch, and the home / away locker rooms
##    (benches, lockers, tactics board, lights)
##  - perimeter wall 4.5 m tall (can't be jumped or climbed), with a small pedestrian gate
##    under the stadium name and the players' entrance behind the stand
## `prepare()` runs when the map loads (bake and game alike): it removes the stray houses
## the map data has inside the stadium and levels the ground under the stand.

const WALL_H := 4.5
const LANES := 6
const LANE_W := 1.22
const ROWS := 18
const ROW_D := 0.85
const ROW_H := 0.42
const ROOM_H := 3.4           # under-stand rooms, floor to ceiling
const SLAB := 0.5
const TUNNEL_W := 5.0
const ROOMS_HALF := 14.0      # locker rooms span u in [-14, 14]
const BOOTH_HALF := 4.5
const BOOTH_D := 3.4


## Frame and sizes of the stadium (empty if the map has none).
static func layout(map: MapData) -> Dictionary:
	var st := {}
	for a in map.areas:
		if a.kind == "stadium":
			st = a
	if st.is_empty():
		return {}
	var poly: PackedVector2Array = st.polygon
	var pitch := {}
	for o in map.areas:
		if o.kind == "pitch" and Geometry2D.is_point_in_polygon(o.center, poly):
			pitch = o
	if pitch.is_empty():
		return {}
	var U := Vector2.from_angle(pitch.angle)
	var V := Vector2(-U.y, U.x)
	var c: Vector2 = pitch.center
	var hl: float = pitch.size.x * 0.5
	var hw: float = pitch.size.y * 0.5
	var r_in := hw + 2.5
	var r_out := r_in + LANES * LANE_W
	# the bends must clear the pitch's corners (they used to cut across them): like a real
	# 400 m track, the straights end where a circle of the inner radius still holds the corner
	var straight := hl - sqrt(maxf(0.0, (r_in - 1.0) * (r_in - 1.0) - hw * hw))
	# the stand goes on the side with more room inside the wall
	var room := {}
	for s in [-1.0, 1.0]:
		var d := r_out
		while d < 200.0 and Geometry2D.is_point_in_polygon(c + V * s * d, poly):
			d += 1.0
		room[s] = d
	var side: float = -1.0 if room[-1.0] >= room[1.0] else 1.0
	var d_front := r_out + 3.4
	var rows := ROWS
	var half_len := 46.0
	var out := {"area": st, "poly": poly, "pitch": pitch, "c": c, "U": U, "V": V, "hl": hl, "hw": hw,
		"r_in": r_in, "r_out": r_out, "straight": straight, "side": side, "d_front": d_front}
	# fit the stand inside the wall: shorter rows first, then fewer of them
	for _i in 40:
		var d_back := d_front + rows * ROW_D
		out.d_back = d_back
		out.rows = rows
		out.half_len = half_len
		var ok := true
		for p in [_p(out, -half_len - 3.0, d_back + 4.0), _p(out, half_len + 3.0, d_back + 4.0)]:
			ok = ok and Geometry2D.is_point_in_polygon(p, poly)
		if ok:
			break
		if half_len > 34.0:
			half_len -= 2.0
		else:
			rows -= 1
	var floor_y := -INF
	for u in [-half_len, 0.0, half_len]:
		var q := _p(out, u, d_front)
		floor_y = maxf(floor_y, map.height_at(q.x, q.y))
	out.floor = floor_y
	return out


## Seats for spectators: [[seat top (world), facing (towards the pitch)], ...], spread over
## the rows, clear of the aisles and the commentary booth.
static func seat_spots(map: MapData, count: int, rng: RandomNumberGenerator) -> Array:
	var L := layout(map)
	if L.is_empty():
		return []
	var deck: float = float(L.floor) + ROOM_H + SLAB
	var hlen: float = L.half_len
	var aisles := [-hlen * 0.5, 0.0, hlen * 0.5]
	var out := []
	var tries := 0
	while out.size() < count and tries < count * 20:
		tries += 1
		var k := rng.randi_range(0, int(L.rows) - 3)
		var u := rng.randf_range(-hlen + 1.0, hlen - 2.5)
		var bad := false
		for a: float in aisles:
			bad = bad or absf(u - a) < 1.3
		var d0: float = float(L.d_front) + k * ROW_D
		if d0 + ROW_D > float(L.d_back) - BOOTH_D - 1.0 and absf(u) < BOOTH_HALF + 1.5:
			bad = true
		for o: Array in out:
			bad = bad or (o[2] == k and absf(float(o[3]) - u) < 1.2)
		if bad:
			continue
		var q := _p(L, u, d0 + ROW_D * 0.7)
		var y := deck + ROW_H * (k + 1) + 0.12     # hips just above the step they sit on
		var face := -(L.V as Vector2) * float(L.side)
		out.append([Vector3(q.x, y, q.y), Vector3(face.x, 0, face.y), k, u])
	return out


## Point at (u along the pitch, d outwards on the stand side).
static func _p(L: Dictionary, u: float, d: float) -> Vector2:
	return L.c + L.U * u + L.V * L.side * d


## Called from MapData.load_dir before the spatial hashes are built.
static func prepare(map: MapData) -> void:
	var L := layout(map)
	if L.is_empty():
		return
	var poly: PackedVector2Array = L.poly
	var kept := []
	for b in map.buildings:
		if not Geometry2D.is_point_in_polygon(b.center, poly):
			kept.append(b)
	map.buildings = kept
	var walls := []
	for w in map.alley_walls:
		if not Geometry2D.is_point_in_polygon((w.a + w.b) * 0.5, poly):
			walls.append(w)
	map.alley_walls = walls
	# level the ground under the stand (and a ramp to the players' entrance behind it)
	var y: float = L.floor
	var lo := Vector2(INF, INF)
	var hi := -lo
	for p in [_p(L, -L.half_len - 20.0, L.d_front - 10.0), _p(L, L.half_len + 20.0, L.d_front - 10.0),
			_p(L, -L.half_len - 20.0, L.d_back + 20.0), _p(L, L.half_len + 20.0, L.d_back + 20.0)]:
		lo = lo.min(p)
		hi = hi.max(p)
	var c0 := clampi(floori((lo.x - map.origin.x) / map.step), 0, map.cols - 1)
	var c1 := clampi(ceili((hi.x - map.origin.x) / map.step), 0, map.cols - 1)
	var r0 := clampi(floori((lo.y - map.origin.y) / map.step), 0, map.rows - 1)
	var r1 := clampi(ceili((hi.y - map.origin.y) / map.step), 0, map.rows - 1)
	for r in range(r0, r1 + 1):
		for c in range(c0, c1 + 1):
			var w: Vector2 = map.origin + Vector2(c, r) * map.step - L.c
			var u := absf(w.dot(L.U))
			var d: float = w.dot(L.V) * L.side
			var du := maxf(0.0, u - L.half_len - 4.0)
			var dd := maxf(0.0, L.d_front - 2.0 - d) + maxf(0.0, d - L.d_back - 2.0) * 0.6
			var k := 1.0 - smoothstep(0.0, 8.0, Vector2(du, dd).length())
			if k > 0.0:
				var i := r * map.cols + c
				map.heights[i] = lerpf(map.heights[i], y, k)


static func build(ctx: Dictionary, L: Dictionary) -> void:
	_track(ctx, L)
	_stand(ctx, L)
	_parking(ctx)


# ---------------------------------------------------------------- parking --

const STALL_W := 2.6
const STALL_D := 5.2
const AISLE := 6.5

static var _lot_cache := {}


## The car park on the patch of land between the roads across from the stadium gate:
## {poly: PackedVector2Array (the lot's edge), axis: Vector2 (along the rows),
##  stalls: [[centre: Vector2, facing: Vector2 (nose in)], ...], lamps: [Vector2], sign: Vector2}
## Empty if there is no such patch. Same answer for the bake and VehicleSpawns.
static func parking_lot(map: MapData) -> Dictionary:
	if _lot_cache.has(map):
		return _lot_cache[map]
	var out := _find_lot(map)
	_lot_cache[map] = out
	return out


static func _find_lot(map: MapData) -> Dictionary:
	var L := layout(map)
	if L.is_empty():
		return {}
	var poly: PackedVector2Array = L.poly
	var centroid := Vector2.ZERO
	for p in poly:
		centroid += p
	centroid /= poly.size()
	# the doors: the players' entrance in the wall behind the stand
	var out_dir: Vector2 = L.V * float(L.side)
	var door := _p(L, 0.0, float(L.d_back))
	for t in 200:
		if not Geometry2D.is_point_in_polygon(door + out_dir, poly):
			break
		door += out_dir
	# the nearest patch of land fully closed in by roads (a fill that runs away is open land)
	var seen := {}
	var pts := PackedVector2Array()
	var best_d := INF
	for ring in range(8, 70, 6):
		for k in 24:
			var q := door + Vector2.from_angle(TAU * k / 24.0) * float(ring)
			var qc := Vector2i(roundi(q.x), roundi(q.y))
			if seen.has(qc) or map.road_clearance(q, true) < 2.0 or Geometry2D.is_point_in_polygon(q, poly):
				continue
			var region := _fill(map, poly, qc, seen, 7000)
			if region.size() < 900 or region.size() >= 7000:
				continue
			# open ground, not a block of houses (their footprints leave holes in the fill)
			var h := Geometry2D.convex_hull(region)
			var area := 0.0
			for i in h.size():
				area += h[i].cross(h[(i + 1) % h.size()])
			if region.size() < absf(area) * 0.5 * 0.85:
				continue
			if float(ring) < best_d:
				best_d = float(ring)
				pts = region
		if not pts.is_empty():
			break
	if pts.is_empty():
		pts = _open_patch(map, poly, door, out_dir)    # out in open land: no roads close it in
	if pts.is_empty():
		return {}
	var gate := door
	var hull := Geometry2D.convex_hull(pts)
	var shrunk := Geometry2D.offset_polygon(hull, -1.2)
	if shrunk.is_empty():
		return {}
	var lot: PackedVector2Array = shrunk[0]
	# rows along the longest edge
	var axis := Vector2.RIGHT
	var best := 0.0
	var edge_a := lot[0]
	for i in lot.size():
		var e := lot[(i + 1) % lot.size()] - lot[i]
		if e.length() > best:
			best = e.length()
			axis = e.normalized()
			edge_a = lot[i]
	var across := Vector2(-axis.y, axis.x)
	# make `across` point into the lot
	var lc := Vector2.ZERO
	for p in lot:
		lc += p
	lc /= lot.size()
	if (lc - edge_a).dot(across) < 0.0:
		across = -across
	var u0 := INF
	var u1 := -INF
	var vmax := 0.0
	for p in lot:
		u0 = minf(u0, (p - edge_a).dot(axis))
		u1 = maxf(u1, (p - edge_a).dot(axis))
		vmax = maxf(vmax, (p - edge_a).dot(across))
	var stalls := []
	# a single row along the edge, then back-to-back double rows with an aisle in front
	var rows := []          # [v of the row's back line, facing sign]
	var v := 0.6
	rows.append([v, 1.0])
	v += STALL_D + AISLE
	while v + STALL_D * 2.0 < vmax:
		rows.append([v + STALL_D, -1.0])
		rows.append([v + STALL_D, 1.0])
		v += STALL_D * 2.0 + AISLE
	for r: Array in rows:
		var vb: float = r[0]
		var sg: float = r[1]
		var u := u0 + 1.0
		while u + STALL_W < u1:
			var c := edge_a + axis * (u + STALL_W * 0.5) + across * (vb + sg * STALL_D * 0.5)
			var ok := true
			var hs := []
			for cu: float in [-0.5, 0.5]:
				for cv: float in [-0.5, 0.5]:
					var q := c + axis * STALL_W * cu + across * STALL_D * cv
					ok = ok and Geometry2D.is_point_in_polygon(q, lot)
					hs.append(map.height_at(q.x, q.y))
			if ok and hs.max() - hs.min() < 0.7:
				# facing: the way a car drives in (towards the back line)
				stalls.append([c, -across * sg])
			u += STALL_W
	if stalls.size() < 6:
		return {}
	var lamps := []
	for i in lot.size():
		var e0 := lot[i]
		var e1 := lot[(i + 1) % lot.size()]
		var n := maxi(1, int(e0.distance_to(e1) / 28.0))
		for k in n:
			lamps.append(e0.lerp(e1, (k + 0.5) / n).lerp(lc, 0.03))
	var sign_at := lot[0]
	var sd := INF
	for p in lot:
		if p.distance_to(gate) < sd:
			sd = p.distance_to(gate)
			sign_at = p.lerp(lc, 0.06)
	return {"poly": lot, "axis": axis, "stalls": stalls, "lamps": lamps, "sign": sign_at, "gate": gate}


## Flood fill (1 m cells) from `start` over land clear of roads, buildings and the stadium;
## stops at `cap` cells (the patch is not closed in).
## A 50 x 36 m stretch of clear ground out from the gate (turned a little either way if
## something is in the way), for a stadium standing in open land. Empty if there is none.
static func _open_patch(map: MapData, poly: PackedVector2Array, door: Vector2, out_dir: Vector2) -> PackedVector2Array:
	for turn: float in [0.0, 0.5, -0.5, 1.0, -1.0, 1.57, -1.57]:
		for dist: float in [30.0, 42.0, 56.0]:
			var o := out_dir.rotated(turn)
			var side := Vector2(-o.y, o.x)
			var c := door + o * dist
			var pts := PackedVector2Array()
			var total := 0
			for i in range(-25, 26):
				for j in range(-18, 19):
					var q := c + side * float(i) + o * float(j)
					q = Vector2(roundf(q.x), roundf(q.y))
					total += 1
					if map.road_clearance(q, true) < 2.0 or map.inside_building(q, 1.5) \
							or Geometry2D.is_point_in_polygon(q, poly) or map.height_at(q.x, q.y) < map.sea_level + 1.0 \
							or not map.contains(q, 5.0):
						continue
					pts.append(q)
			if pts.size() >= total * 0.85:
				return pts
	return PackedVector2Array()


static func _fill(map: MapData, poly: PackedVector2Array, start: Vector2i, seen: Dictionary, cap: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var todo: Array[Vector2i] = [start]
	var mine := {}
	while not todo.is_empty() and pts.size() < cap:
		var c: Vector2i = todo.pop_back()
		if mine.has(c):
			continue
		mine[c] = true
		seen[c] = true
		var p := Vector2(c)
		if map.road_clearance(p, true) < 1.0 or map.inside_building(p, 1.5) \
				or Geometry2D.is_point_in_polygon(p, poly) or map.height_at(p.x, p.y) < map.sea_level + 1.0 \
				or not map.contains(p, 5.0):
			continue
		pts.append(p)
		for o: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if not mine.has(c + o):
				todo.append(c + o)
	return pts


static func _parking(ctx: Dictionary) -> void:
	var map: MapData = ctx.map
	var m: Dictionary = ctx.m
	var P := parking_lot(map)
	if P.is_empty():
		print("[bake] stadium car park: no room found")
		return
	var lot: PackedVector2Array = P.poly
	LandmarkBuilder._drape(ctx, m.road, lot, 0.05)
	# kerb all round
	for i in lot.size():
		LandmarkBuilder._drape_line(ctx, m.stone, lot[i], lot[(i + 1) % lot.size()], 0.25, 0.12)
	var axis: Vector2 = P.axis
	for st: Array in P.stalls:
		var c: Vector2 = st[0]
		var f: Vector2 = st[1]
		# side lines (shared with the neighbour) and a wheel stop at the back
		for s: float in [-0.5, 0.5]:
			var a := c + axis * STALL_W * s - f * STALL_D * 0.5
			LandmarkBuilder._drape_line(ctx, m.line, a, a + f * STALL_D, 0.1, 0.075)
		var back := c + f * (STALL_D * 0.5 - 0.6)
		var y := LandmarkBuilder._ground(ctx, back)
		LandmarkBuilder._box(LandmarkBuilder._chunk(ctx, back), m.stone, Vector3(back.x, y, back.y),
			Vector3(1.6, 0.14, 0.2), axis, false)
	for lp: Vector2 in P.lamps:
		var y := LandmarkBuilder._ground(ctx, lp)
		var mb := LandmarkBuilder._chunk(ctx, lp)
		AntennaBuilder.beam(mb, m.metal, Vector3(lp.x, y, lp.y), Vector3(lp.x, y + 6.5, lp.y), 0.14, true)
		LandmarkBuilder._box(mb, m.metal, Vector3(lp.x, y + 6.4, lp.y), Vector3(0.9, 0.12, 0.35), axis, false)
		LandmarkBuilder._box(mb, m.lamp, Vector3(lp.x, y + 6.36, lp.y), Vector3(0.7, 0.05, 0.25), axis, false)
	# the P sign by the way in from the gate
	var sp: Vector2 = P.sign
	var sy := LandmarkBuilder._ground(ctx, sp)
	var mbs := LandmarkBuilder._chunk(ctx, sp)
	AntennaBuilder.beam(mbs, m.metal, Vector3(sp.x, sy, sp.y), Vector3(sp.x, sy + 2.6, sp.y), 0.08, true)
	var face: Vector2 = ((P.gate as Vector2) - sp).normalized()
	var right := Vector2(-face.y, face.x)
	LandmarkBuilder._box(mbs, m.dev_blue if m.has("dev_blue") else m.metal, Vector3(sp.x, sy + 2.4, sp.y) + Vector3(face.x, 0, face.y) * 0.06,
		Vector3(0.9, 0.9, 0.06), right, false)
	var lbl := Label3D.new()
	lbl.text = "P"
	lbl.font_size = 96
	lbl.pixel_size = 0.008
	lbl.outline_size = 0
	lbl.modulate = Color.WHITE
	lbl.position = Vector3(sp.x, sy + 2.85, sp.y) + Vector3(face.x, 0, face.y) * 0.1
	lbl.rotation.y = DevKit.yaw_facing(face)
	lbl.double_sided = false
	lbl.visibility_range_end = 120.0
	ctx.signs.add_child(lbl)
	print("[bake] stadium car park: %d bays, %d lamps" % [P.stalls.size(), P.lamps.size()])


# ------------------------------------------------------------------ track --

## Oval centre line point at parameter t (0..1) for a lane offset r from the curve centres.
static func _oval(L: Dictionary, r: float, t: float) -> Vector2:
	var s: float = L.straight
	var per := 2.0 * (2.0 * s) + 2.0 * PI * r
	var x := fposmod(t, 1.0) * per
	var uv: Vector2
	if x < 2.0 * s:
		uv = Vector2(-s + x, -r)
	elif x < 2.0 * s + PI * r:
		var a := -PI * 0.5 + (x - 2.0 * s) / r
		uv = Vector2(s + cos(a) * r, sin(a) * r)
	elif x < 4.0 * s + PI * r:
		uv = Vector2(s - (x - 2.0 * s - PI * r), r)
	else:
		var a := PI * 0.5 + (x - 4.0 * s - PI * r) / r
		uv = Vector2(-s + cos(a) * r, sin(a) * r)
	return L.c + L.U * uv.x + L.V * uv.y


static func _track(ctx: Dictionary, L: Dictionary) -> void:
	var m: Dictionary = ctx.m
	const N := 96
	for i in N:
		var t0 := float(i) / N
		var t1 := float(i + 1) / N
		var quad := PackedVector2Array([_oval(L, L.r_in, t0), _oval(L, L.r_in, t1), _oval(L, L.r_out, t1), _oval(L, L.r_out, t0)])
		LandmarkBuilder._drape(ctx, m.tartan, quad, 0.035)
	for lane in LANES + 1:
		var r: float = L.r_in + lane * LANE_W
		for i in N:
			LandmarkBuilder._drape_line(ctx, m.line, _oval(L, r, float(i) / N), _oval(L, r, float(i + 1) / N), 0.06, 0.045)
	# start / finish line across the home straight
	var a := _oval(L, L.r_in, 0.02)
	var b := _oval(L, L.r_out, 0.02)
	LandmarkBuilder._drape_line(ctx, m.line, a, b, 0.4, 0.045)


# ------------------------------------------------------------------ stand --

## Box helper in stand coordinates: (u, d) is the centre of the footprint, y its bottom.
static func _b(ctx: Dictionary, L: Dictionary, mat: Material, u: float, d: float, y: float,
		su: float, sy: float, sd: float, collide := true) -> void:
	var p := _p(L, u, d)
	LandmarkBuilder._box(LandmarkBuilder._chunk(ctx, p), mat, Vector3(p.x, y, p.y), Vector3(su, sy, sd), L.U, collide)


static func _stand(ctx: Dictionary, L: Dictionary) -> void:
	var m: Dictionary = ctx.m
	var F: float = L.floor
	var df: float = L.d_front
	var db: float = L.d_back
	var hlen: float = L.half_len
	var rows: int = L.rows
	var depth := db - df
	var mid := (df + db) * 0.5
	var deck := F + ROOM_H + SLAB                     # top of the ceiling slab
	var top := func(k: int) -> float: return deck + ROW_H * (k + 1)
	var last: float = top.call(rows - 1)
	var base := F - 1.2                               # walls reach into the ground
	# floor and ceiling of the rooms underneath
	_b(ctx, L, m.pool_deck, 0, mid, F - 0.2, ROOMS_HALF * 2.0 + 0.4, 0.3, depth + 0.4)
	_b(ctx, L, m.stone, 0, mid, F + ROOM_H, hlen * 2.0, SLAB, depth)
	# seating rows: concrete steps, seats in flag colours, aisles with half steps
	var aisles := [-hlen * 0.5, 0.0, hlen * 0.5]
	var seat_mats := [m.flag_blue, m.flag_blue, m.flag_white, m.flag_red, m.flag_white, m.flag_blue]
	for k in rows:
		var d0 := df + k * ROW_D
		var y0: float = deck if k == 0 else top.call(k - 1)
		_b(ctx, L, m.stone, 0, d0 + ROW_D * 0.5, deck, hlen * 2.0, top.call(k) - deck, ROW_D)
		var seat: Material = seat_mats[(k / 3) % seat_mats.size()]
		var booth_row := d0 + ROW_D > db - BOOTH_D
		var edges := [-hlen + 0.3]
		for a in aisles:
			edges.append(a - 0.75)
			edges.append(a + 0.75)
		edges.append(hlen - 1.8 if k == 0 else hlen - 0.3)     # stair landing on row 0
		for j in range(0, edges.size(), 2):
			var u0: float = edges[j]
			var u1: float = edges[j + 1]
			if booth_row and u1 > -BOOTH_HALF - 0.5 and u0 < BOOTH_HALF + 0.5:
				# the booth sits here: seats only beside it
				if u0 < -BOOTH_HALF - 0.5:
					_b(ctx, L, seat, (u0 - BOOTH_HALF - 0.5) * 0.5, d0 + ROW_D * 0.7, top.call(k), -BOOTH_HALF - 0.5 - u0, 0.42, 0.38, false)
				if u1 > BOOTH_HALF + 0.5:
					_b(ctx, L, seat, (u1 + BOOTH_HALF + 0.5) * 0.5, d0 + ROW_D * 0.7, top.call(k), u1 - BOOTH_HALF - 0.5, 0.42, 0.38, false)
				continue
			_b(ctx, L, seat, (u0 + u1) * 0.5, d0 + ROW_D * 0.7, top.call(k), u1 - u0, 0.42, 0.38, false)
		for a in aisles:
			if k > 0:
				_b(ctx, L, m.stone, a, d0 + ROW_D * 0.25, y0, 1.4, ROW_H * 0.5 + ROW_H, ROW_D * 0.5)
		# side walls, stepped with the rows, railing height above them
		for s in [-1.0, 1.0]:
			_b(ctx, L, m.stadium_wall, s * (hlen + 0.15), d0 + ROW_D * 0.5, base, 0.3, top.call(k) + 1.0 - base, ROW_D)
	# front wall with the players' tunnel, parapet in front of row 0
	var tw := TUNNEL_W * 0.5
	for s in [-1.0, 1.0]:
		var u0 := tw
		var u1 := hlen
		_b(ctx, L, m.stadium_wall, s * (u0 + u1) * 0.5, df - 0.15, base, u1 - u0, deck + 1.0 - base, 0.3)
	_b(ctx, L, m.stadium_wall, 0, df - 0.15, F + 3.0, TUNNEL_W, deck + 1.0 - F - 3.0, 0.3)
	# the tunnel mouth: a short canopy out onto the walkway, with the club colours
	_b(ctx, L, m.flag_blue, 0, df - 1.6, F + 3.0, TUNNEL_W + 0.6, 0.25, 2.6, false)
	for s in [-1.0, 1.0]:
		_b(ctx, L, m.metal, s * (tw + 0.15), df - 2.75, F - 0.2, 0.15, 3.25, 0.15)
	# side stairs from the walkway up to row 0, along the front wall at both ends
	var steps := ceili((deck + ROW_H - F) / 0.27)
	for s in [-1.0, 1.0]:
		for i in steps:
			var u: float = s * (hlen - 0.9 - (steps - 1 - i) * 0.3)
			var h := (i + 1) * (deck + ROW_H - F) / steps
			_b(ctx, L, m.stone, u, df - 0.95, F - 0.3, 0.3, h + 0.3, 1.3)
		# handrail on the open side, and an opening in the parapet onto row 0
		var ua: float = s * (hlen - 0.9 - (steps - 1) * 0.3 * 0.5)
		var len := steps * 0.3
		_b(ctx, L, m.metal, ua, df - 1.65, F + (deck + ROW_H - F) * 0.5 + 0.9, len, 0.06, 0.06, false)
	# back wall: players' entrance in the middle
	var bw := 3.2
	for s in [-1.0, 1.0]:
		_b(ctx, L, m.stadium_wall, s * (bw + hlen) * 0.5, db + 0.15, base, hlen - bw, last - base, 0.3)
	_b(ctx, L, m.stadium_wall, 0, db + 0.15, F + 3.2, bw * 2.0, last - F - 3.2, 0.3)
	# parapet along the top, open where the ladder arrives
	var lu := BOOTH_HALF + 1.5
	for seg in [[-hlen, lu - 0.8], [lu + 0.8, hlen]]:
		_b(ctx, L, m.stadium_wall, (seg[0] + seg[1]) * 0.5, db + 0.15, last, seg[1] - seg[0], 1.1, 0.3)
	_b(ctx, L, m.flag_blue, 0, db + 0.9, F + 3.25, bw * 2.0 + 0.6, 0.25, 1.6, false)
	LandmarkBuilder._sign(ctx, _p(L, 0, db + 0.32), F + 3.95, L.V * L.side, "ACESSO JOGADORES", "stadium", 64, 0.006,
		bw * 2.0, LandmarkBuilder.FEATURE_RANGE)
	_rooms(ctx, L)
	_booth(ctx, L)
	# floodlight-like lamps along the roof edge of the back wall
	for u in range(-int(hlen) + 6, int(hlen) - 5, 12):
		_b(ctx, L, m.metal, u, db + 0.15, last + 1.1, 0.2, 2.5, 0.2, false)
		_b(ctx, L, m.lamp, u, db - 0.3, last + 3.4, 1.6, 0.8, 0.2, false)


## Corridor from the back door to the tunnel, home and away locker rooms on either side.
static func _rooms(ctx: Dictionary, L: Dictionary) -> void:
	var m: Dictionary = ctx.m
	var F: float = L.floor
	var df: float = L.d_front
	var db: float = L.d_back
	var depth := db - df
	var mid := (df + db) * 0.5
	var tw := TUNNEL_W * 0.5
	var door := 1.6
	for s in [-1.0, 1.0]:
		# corridor wall with a door into the locker room
		var u: float = s * (tw + 0.1)
		_b(ctx, L, m.pool_deck, u, (df + mid - door * 0.5) * 0.5, F, 0.2, ROOM_H, mid - door * 0.5 - df)
		_b(ctx, L, m.pool_deck, u, (mid + door * 0.5 + db) * 0.5, F, 0.2, ROOM_H, db - mid - door * 0.5)
		_b(ctx, L, m.pool_deck, u, mid, F + 2.3, 0.2, ROOM_H - 2.3, door)
		# end wall of the room (the rest under the stand is closed off)
		_b(ctx, L, m.pool_deck, s * (ROOMS_HALF + 0.1), mid, F, 0.2, ROOM_H, depth)
		# lockers along the end wall, benches in front of them and down the middle
		_b(ctx, L, m.metal, s * (ROOMS_HALF - 0.3), mid, F, 0.4, 2.0, depth - 2.0)
		for k in int((depth - 2.0) / 0.6):
			var d := df + 1.0 + k * 0.6
			_b(ctx, L, m.net, s * (ROOMS_HALF - 0.52), d, F + 0.1, 0.02, 1.8, 0.03, false)
		_b(ctx, L, m.roof_tile, s * (ROOMS_HALF - 1.4), mid, F, 0.45, 0.45, depth - 3.0)
		_b(ctx, L, m.roof_tile, s * (tw + 5.5), mid, F, 0.45, 0.45, depth * 0.5)
		# tactics board on the back wall and the team name over the door
		_b(ctx, L, m.white, s * (tw + 5.5), db - 0.08, F + 1.0, 3.0, 1.6, 0.06, false)
		var team := "CASA" if s < 0.0 else "VISITANTES"
		var n: Vector2 = (L.U as Vector2) * (-s)
		LandmarkBuilder._sign(ctx, _p(L, u - s * 0.12, mid), F + 2.55, n, team, "stadium", 48, 0.006, 2.4, 40.0)
		_light(ctx, L, s * (tw + ROOMS_HALF) * 0.5, mid, F + ROOM_H - 0.3, 9.0)
	_light(ctx, L, 0, mid, F + ROOM_H - 0.3, 8.0)


static func _light(ctx: Dictionary, L: Dictionary, u: float, d: float, y: float, rng: float) -> void:
	var p := _p(L, u, d)
	var light := OmniLight3D.new()
	light.name = "StadiumLight%d" % ctx.signs.get_child_count()
	light.position = Vector3(p.x, y, p.y)
	light.omni_range = rng
	light.light_energy = 1.2
	light.light_color = Color(1.0, 0.96, 0.88)
	light.distance_fade_enabled = true
	light.distance_fade_begin = 40.0
	light.distance_fade_length = 10.0
	ctx.signs.add_child(light)
	_b(ctx, L, ctx.m.lamp, u, d, y + 0.22, 1.2, 0.06, 0.25, false)


## Commentary booth on the very top of the stand, glass front facing the pitch; reached by
## a ladder up the back wall.
static func _booth(ctx: Dictionary, L: Dictionary) -> void:
	var m: Dictionary = ctx.m
	var F: float = L.floor
	var db: float = L.d_back
	var deck := F + ROOM_H + SLAB
	var last: float = deck + ROW_H * L.rows
	var d0 := db - BOOTH_D
	var w := BOOTH_HALF * 2.0
	# floor block over the top rows
	_b(ctx, L, m.stone, 0, d0 + BOOTH_D * 0.5, deck, w + 1.0, last - deck, BOOTH_D)
	const H := 2.6
	_b(ctx, L, m.stadium_wall, 0, db - 0.1, last, w, H, 0.2)                   # back
	_b(ctx, L, m.stadium_wall, -BOOTH_HALF, d0 + BOOTH_D * 0.5, last, 0.2, H, BOOTH_D)    # side
	# door side: wall with a doorway towards the ladder
	_b(ctx, L, m.stadium_wall, BOOTH_HALF, d0 + 0.6, last, 0.2, H, 1.2)
	_b(ctx, L, m.stadium_wall, BOOTH_HALF, db - 0.4, last, 0.2, H, 0.6)
	_b(ctx, L, m.stadium_wall, BOOTH_HALF, d0 + 1.2 + (BOOTH_D - 2.0) * 0.5, last + 2.1, 0.2, H - 2.1, BOOTH_D - 2.0)
	_b(ctx, L, m.stadium_wall, 0, d0 + 0.1, last, w, 1.0, 0.2)                 # low front wall
	# window: see-through glass that breaks (and comes back later)
	var pane_w := (w - 0.2) / 3.0
	for k in 3:
		var u := (k - 1) * (pane_w + 0.1)
		var gp := _p(L, u, d0 + 0.1)
		ctx.signs.add_child(BreakableGlass.make(Vector3(pane_w, H - 1.2, 0.05), Vector3(gp.x, last + 1.0, gp.y), L.U))
		if k < 2:
			_b(ctx, L, m.stadium_wall, u + (pane_w + 0.1) * 0.5, d0 + 0.1, last + 1.0, 0.1, H - 1.2, 0.12)
	_b(ctx, L, m.stadium_wall, 0, d0 + 0.1, last + H - 0.2, w, 0.2, 0.2)
	_b(ctx, L, m.stone, 0, d0 + BOOTH_D * 0.5 - 0.3, last + H, w + 1.2, 0.25, BOOTH_D + 1.0)   # roof
	# desk with microphones and two monitors
	_b(ctx, L, m.roof_tile, 0, d0 + 0.6, last, w - 1.0, 0.8, 0.6)
	for u in [-1.6, 1.6]:
		_b(ctx, L, m.glass, u, d0 + 0.7, last + 0.8, 0.6, 0.4, 0.05, false)
		_b(ctx, L, m.metal, u * 0.4, d0 + 0.5, last + 0.8, 0.04, 0.3, 0.04, false)
	LandmarkBuilder._sign(ctx, _p(L, 0, d0 - 0.02), last + H + 0.62, -L.V * L.side, "RÁDIO MORABEZA", "stadium", 56, 0.006,
		w - 0.5, LandmarkBuilder.FEATURE_RANGE)
	# ladder from the ground up the back of the stand, landing beside the booth door
	var lad := _p(L, BOOTH_HALF + 1.5, db + 0.3)
	var mb := LandmarkBuilder._chunk(ctx, lad)
	var n: Vector2 = L.V * L.side
	DevKit.ladder(mb, ctx.signs, m, Vector3(lad.x, F, lad.y), Vector3(n.x, 0, n.y), last)
