class_name VehicleModel
extends RefCounted
## Builds the vehicle scenes procedurally (run by tools/bake_vehicles.gd). Bodies are side
## profiles extruded across the width, with real wheel arches cut into them, a glass
## greenhouse with painted pillars and roof, and the details that make each one readable at
## GTA distance: grille, lights, bumpers, mirrors, roof racks, snorkel, flatbed, interior with
## seats and steering wheel, and the model name in chrome on the lower rear.
##
## Coordinates: u = metres forward, v = metres up, x = metres to the right. P(u, v, x) maps to
## Godot space (forward is -Z). The driver sits on the left.
##
## Scene layout (read by Vehicle):
##   Vehicle (RigidBody3D)
##     Shape* (CollisionShape3D)
##     Visual (Node3D: the bike leans this)
##       Body (MeshInstance3D)       paint/tail/head surfaces get per-vehicle copies
##       Wheels/W_FL .. (Node3D at the wheel centre) / Steer / Spin / Mesh
##       DoorL / DoorR (hinges) / Mesh, DoorSlide (HiAce sliding door, passenger side)
##       Seat (Marker3D: where the driver's hips go)
##       Badge (MeshInstance3D, TextMesh)
##     DoorSpot (Marker3D: driver stands here, facing the car, to open the door / mount),
##     DoorSpotR (the same on the passenger side)
##     EnginePoint (Marker3D: water above it kills the engine)

const GLASS_H := 0.004    # pillars sit this far outside the glass


static func P(u: float, v: float, x: float) -> Vector3:
	return Vector3(x, v, -u)


static func build(id: String, mats: Dictionary) -> RigidBody3D:
	var spec := VehicleCatalog.raw_spec(id)       # drawn at the measured size, scaled at the end
	var veh := RigidBody3D.new()
	veh.name = id.to_pascal_case()
	veh.set_script(load("res://scripts/vehicles/vehicle.gd"))
	veh.set("model_id", id)
	veh.mass = spec.mass
	veh.collision_layer = 4
	veh.collision_mask = 1 | 4 | 8
	veh.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	veh.center_of_mass = Vector3(0, spec.com_y, 0)
	veh.continuous_cd = true
	# our own drag (Vehicle): the project's default damping would cap the top speed
	veh.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	veh.linear_damp = 0.0
	veh.angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	veh.angular_damp = 0.8
	var visual := Node3D.new()
	visual.name = "Visual"
	veh.add_child(visual)
	var mb := MeshBuilder.new()
	var d := {}       # filled by the model: shapes, seat, door, door_spot, engine, badge
	match String(spec.kind):
		"truck":
			d = _dynamo(mb, mats, spec)
		"van":
			d = _aluguer(mb, mats, spec)
		"pickup":
			d = _hilo(mb, mats, spec)
		"wagon":
			d = _cruiser(mb, mats, spec)
		"quad":
			d = _quad(mb, mats, spec)
		"bike":
			d = _bike(mb, mats, spec)
		"super":
			d = _ferrarghini(mb, mats, spec)
	var body := MeshInstance3D.new()
	body.name = "Body"
	body.mesh = mb.commit()
	visual.add_child(body)
	# collision
	var i := 0
	for s: Array in d.shapes:
		var cs := CollisionShape3D.new()
		cs.name = "Shape%d" % i
		var size: Vector3 = s[1]
		var low: bool = (s[0] as Vector3).y - size.y * 0.5 < LOW_BODY
		cs.shape = chamfered_box(size) if low else _box_shape(size)
		cs.position = s[0]
		veh.add_child(cs)
		i += 1
	# wheels
	var wheels := Node3D.new()
	wheels.name = "Wheels"
	visual.add_child(wheels)
	var r: float = spec.radius
	var tw: float = spec.tyre_w
	var axles: Array = spec.axles
	var front_mesh := _wheel_mesh(r, tw, false, mats)
	var rear_mesh := _wheel_mesh(r, tw, bool(spec.dual_rear), mats)
	var single := String(spec.kind) == "bike"
	for ax in 2:
		for side: float in ([0.0] if single else [-1.0, 1.0]):
			var w := Node3D.new()
			w.name = "W_%s%s" % ["F" if ax == 0 else "R", "C" if single else ("L" if side < 0 else "R")]
			w.position = P(axles[ax], r, side * float(spec.track) * 0.5)
			w.set_meta("front", ax == 0)
			var steer := Node3D.new()
			steer.name = "Steer"
			var spin := Node3D.new()
			spin.name = "Spin"
			var m := MeshInstance3D.new()
			m.name = "Mesh"
			m.mesh = front_mesh if ax == 0 else rear_mesh
			if side < 0:
				m.rotation.y = PI      # rim faces outwards on the left too
			wheels.add_child(w)
			w.add_child(steer)
			steer.add_child(spin)
			spin.add_child(m)
	# doors
	for dn: String in d.get("doors", {}):
		var door: Dictionary = d.doors[dn]
		var hinge := Node3D.new()
		hinge.name = dn
		hinge.position = door.hinge
		var dm := MeshInstance3D.new()
		dm.name = "Mesh"
		dm.mesh = (door.mb as MeshBuilder).commit()
		hinge.add_child(dm)
		visual.add_child(hinge)
	var seat := Marker3D.new()
	seat.name = "Seat"
	seat.position = d.seat
	visual.add_child(seat)
	var spot := Marker3D.new()
	spot.name = "DoorSpot"
	spot.position = d.door_spot
	spot.rotation.y = -PI * 0.5     # facing +X: towards the car from its left side
	veh.add_child(spot)
	# the passenger side: mirrored (GTA: get in on the passenger side and slide across)
	var spot_r := Marker3D.new()
	spot_r.name = "DoorSpotR"
	spot_r.position = Vector3(-(d.door_spot as Vector3).x, (d.door_spot as Vector3).y, (d.door_spot as Vector3).z)
	spot_r.rotation.y = PI * 0.5
	veh.add_child(spot_r)
	var eng := Marker3D.new()
	eng.name = "EnginePoint"
	eng.position = d.engine
	veh.add_child(eng)
	# the badge: model name in chrome on the lower rear (GTA)
	for b: Array in d.badges:
		var tm := TextMesh.new()
		tm.text = spec.badge
		tm.font = _badge_font()
		tm.font_size = 48
		tm.pixel_size = float(b[2]) / 48.0
		tm.depth = 0.008
		tm.material = mats.badge
		var bi := MeshInstance3D.new()
		bi.name = "Badge"
		bi.mesh = tm
		bi.position = b[0]
		bi.rotation.y = b[1]
		visual.add_child(bi)
	if d.has("spare"):
		var sp := MeshInstance3D.new()
		sp.name = "Spare"
		sp.mesh = rear_mesh
		sp.position = d.spare
		sp.rotation.y = -PI * 0.5
		visual.add_child(sp)
	veh.set_meta("half_size", d.half)
	var k := VehicleCatalog.size_scale(id)
	if k != 1.0:
		_rescale(veh, k)
		veh.set_meta("half_size", (d.half as Vector3) * k)
		veh.center_of_mass *= k
	return veh


const LOW_BODY := 1.0      # m: a body box with its bottom below this gets chamfered lower edges


static func _box_shape(size: Vector3) -> BoxShape3D:
	var box := BoxShape3D.new()
	box.size = size
	return box


## A box whose lower edges are cut away like a real car's bumpers and sills: the bottom face is
## shorter (approach and departure angles) and a little narrower, so a kerb, a rock or a crest
## meets a slope that lifts the car instead of a corner that digs in.
static func chamfered_box(size: Vector3) -> ConvexPolygonShape3D:
	var h := size * 0.5
	var cut_y := minf(0.3, size.y * 0.45)     # how high up the ends the cut reaches
	var cut_z := minf(0.6, size.z * 0.15)     # how far in under the car the bottom starts
	var cut_x := minf(0.18, size.x * 0.12)
	var pts := PackedVector3Array()
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			pts.append(Vector3(sx * h.x, h.y, sz * h.z))                               # top
			pts.append(Vector3(sx * h.x, -h.y + cut_y, sz * h.z))                      # end, above the cut
			pts.append(Vector3(sx * (h.x - cut_x), -h.y, sz * (h.z - cut_z)))           # bottom, cut in
	var shape := ConvexPolygonShape3D.new()
	shape.points = pts
	return shape


## Everything `k` times bigger: places, meshes, collision shapes (the physics reads the same
## scaled sizes from VehicleCatalog.spec).
static func _rescale(n: Node, k: float) -> void:
	for c in n.get_children():
		if c is CollisionShape3D:
			var cs := c as CollisionShape3D
			cs.position *= k
			if cs.shape is BoxShape3D:
				(cs.shape as BoxShape3D).size *= k
			elif cs.shape is SphereShape3D:
				(cs.shape as SphereShape3D).radius *= k
			elif cs.shape is ConvexPolygonShape3D:
				var cv := cs.shape as ConvexPolygonShape3D
				var pts := cv.points
				for j in pts.size():
					pts[j] *= k
				cv.points = pts
		elif c is GeometryInstance3D:
			# a mesh (and anything on it) grows with its node
			(c as Node3D).position *= k
			(c as Node3D).scale *= k
		elif c is Node3D:
			(c as Node3D).position *= k
			_rescale(c, k)
		else:
			_rescale(c, k)


static func _badge_font() -> Font:
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["DejaVu Sans", "Liberation Sans", "Arial", "Helvetica"])
	f.font_weight = 800
	f.font_italic = true
	return f


# ------------------------------------------------------------------ helpers --

static func _box(mb: MeshBuilder, mat: Material, c: Vector3, s: Vector3, basis := Basis()) -> void:
	var h := s * 0.5
	var corners: Array[Vector3] = []
	for k in 8:
		var o := Vector3(h.x if k & 1 else -h.x, h.y if k & 2 else -h.y, h.z if k & 4 else -h.z)
		corners.append(c + basis * o)
	# corner bits: 1 = +x, 2 = +y, 4 = +z
	var faces := [[0, 1, 5, 4, Vector3.DOWN], [2, 6, 7, 3, Vector3.UP], [0, 2, 3, 1, Vector3.FORWARD],
		[4, 5, 7, 6, Vector3.BACK], [0, 4, 6, 2, Vector3.LEFT], [1, 3, 7, 5, Vector3.RIGHT]]
	for f: Array in faces:
		var n: Vector3 = basis * (f[4] as Vector3)
		mb.add_quad(mat, corners[f[0]], corners[f[1]], corners[f[2]], corners[f[3]], n)


## Box given in (u, v, x) centre and (length, height, width) size.
static func _ub(mb: MeshBuilder, mat: Material, u: float, v: float, x: float, l: float, h: float, w: float) -> void:
	_box(mb, mat, P(u, v, x), Vector3(w, h, l))


## Box on both sides (x and -x).
static func _ub2(mb: MeshBuilder, mat: Material, u: float, v: float, x: float, l: float, h: float, w: float) -> void:
	_ub(mb, mat, u, v, x, l, h, w)
	_ub(mb, mat, u, v, -x, l, h, w)


static func _tube(mb: MeshBuilder, mat: Material, a: Vector3, b: Vector3, r: float, seg := 8, caps := true) -> void:
	var ax := b - a
	if ax.length() < 1e-4:
		return
	var dir := ax.normalized()
	var t := dir.cross(Vector3.UP if absf(dir.y) < 0.9 else Vector3.RIGHT).normalized()
	var bt := dir.cross(t)
	for i in seg:
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		var d0 := t * cos(a0) + bt * sin(a0)
		var d1 := t * cos(a1) + bt * sin(a1)
		mb.add_quad(mat, a + d0 * r, a + d1 * r, b + d1 * r, b + d0 * r, (d0 + d1).normalized())
		if caps:
			mb.add_tri(mat, a, a + d0 * r, a + d1 * r, -dir)
			mb.add_tri(mat, b, b + d1 * r, b + d0 * r, dir)


## Extrudes a profile (u, v) polygon between x0 and x1. edge_mats[i] overrides the material of
## edge i (prof[i] -> prof[i+1]); cap_mat the two side faces.
static func _extrude(mb: MeshBuilder, mat: Material, prof: PackedVector2Array, x0: float, x1: float,
		cap_mat: Material = null, edge_mats := {}) -> void:
	var area := 0.0
	var n := prof.size()
	for i in n:
		var a := prof[i]
		var b := prof[(i + 1) % n]
		area += a.x * b.y - b.x * a.y
	var tris := Geometry2D.triangulate_polygon(prof)
	if tris.is_empty():
		push_warning("vehicle profile does not triangulate (self-intersecting?): %s" % prof)
	var cm := cap_mat if cap_mat else mat
	for k in range(0, tris.size(), 3):
		var a := prof[tris[k]]
		var b := prof[tris[k + 1]]
		var c := prof[tris[k + 2]]
		mb.add_tri(cm, P(a.x, a.y, x0), P(b.x, b.y, x0), P(c.x, c.y, x0), Vector3.LEFT)
		mb.add_tri(cm, P(a.x, a.y, x1), P(b.x, b.y, x1), P(c.x, c.y, x1), Vector3.RIGHT)
	for i in n:
		var a := prof[i]
		var b := prof[(i + 1) % n]
		var d := b - a
		if d.length() < 1e-5:
			continue
		var o := Vector2(d.y, -d.x).normalized() * (1.0 if area > 0.0 else -1.0)
		var m: Material = edge_mats.get(i, mat)
		mb.add_quad(m, P(a.x, a.y, x0), P(b.x, b.y, x0), P(b.x, b.y, x1), P(a.x, a.y, x1), Vector3(0, o.y, -o.x))


## Lower body side profile: bottom at vb from u_rear to u_front with an arch of radius R over
## each wheel (centre height vc), then `top` (points from the front to the rear).
static func _arched(u_rear: float, u_front: float, vb: float, wheel_u: Array, R: float, vc: float,
		top: Array) -> PackedVector2Array:
	var p := PackedVector2Array()
	p.append(Vector2(u_rear, vb))
	var us := wheel_u.duplicate()
	us.sort()
	var th0 := asin(clampf((vb - vc) / R, -1.0, 1.0)) if vb > vc else 0.0
	for uw: float in us:
		for k in 11:
			var th := lerpf(PI - th0, th0, k / 10.0)
			p.append(Vector2(uw + R * cos(th), vc + R * sin(th)))
	p.append(Vector2(u_front, vb))
	for t: Vector2 in top:
		p.append(t)
	return p


## A flat strip (pillar, trim, seam) on the side plane x, from a to b in (u, v), width w.
static func _strip(mb: MeshBuilder, mat: Material, a: Vector2, b: Vector2, x: float, w: float) -> void:
	var d := (b - a).normalized()
	var o := Vector2(-d.y, d.x) * w * 0.5
	var n := Vector3.RIGHT if x > 0.0 else Vector3.LEFT
	mb.add_quad(mat, P(a.x + o.x, a.y + o.y, x), P(b.x + o.x, b.y + o.y, x), P(b.x - o.x, b.y - o.y, x),
		P(a.x - o.x, a.y - o.y, x), n)


static func _strip2(mb: MeshBuilder, mat: Material, a: Vector2, b: Vector2, x: float, w: float) -> void:
	_strip(mb, mat, a, b, x, w)
	_strip(mb, mat, a, b, -x, w)


## Glass greenhouse (CCW profile: bottom rear, bottom front, windscreen top, roof rear...) with
## the windscreen and rear window in glass and the roof in paint, plus pillars on both sides at
## the given u positions.
static func _greenhouse(mb: MeshBuilder, mats: Dictionary, prof: PackedVector2Array, hw: float,
		edge_mats: Dictionary, pillars: Array, pillar_w := 0.09) -> void:
	_extrude(mb, mats.paint, prof, -hw, hw, mats.glass, edge_mats)
	# cabin floor at the beltline, seen through the glass (hides the body's top face)
	var fv := prof[0].y + 0.004
	mb.add_quad(mats.interior, P(prof[0].x, fv, -hw), P(prof[1].x, fv, -hw), P(prof[1].x, fv, hw), P(prof[0].x, fv, hw), Vector3.UP)
	var n := prof.size()
	var x := hw + GLASS_H
	# frame all around the side window
	for i in n:
		_strip2(mb, mats.paint, prof[i], prof[(i + 1) % n], x, pillar_w)
	# vertical pillars between the windows
	var lo := prof[0].y
	for u: float in pillars:
		var top := _roof_at(prof, u)
		_strip2(mb, mats.paint, Vector2(u, lo), Vector2(u, top), x, pillar_w * 1.2)


## Height of the profile's upper edge at u (for pillars).
static func _roof_at(prof: PackedVector2Array, u: float) -> float:
	var best := -INF
	var n := prof.size()
	for i in n:
		var a := prof[i]
		var b := prof[(i + 1) % n]
		if (u - a.x) * (u - b.x) <= 0.0 and absf(b.x - a.x) > 1e-4:
			best = maxf(best, lerpf(a.y, b.y, (u - a.x) / (b.x - a.x)))
	return best if best > -INF else prof[0].y


## Tyre with tread blocks, rim with spokes (so the spin shows) and hub. Axis along X, the rim
## faces +X. dual: twin rear tyres (trucks).
static func _wheel_mesh(r: float, w: float, dual: bool, mats: Dictionary) -> ArrayMesh:
	var mb := MeshBuilder.new()
	var tyres := [[0.0, w]] if not dual else [[w * 0.55, w], [-w * 0.55, w]]
	var seg := 18
	for t: Array in tyres:
		var xc: float = t[0]
		var hw: float = float(t[1]) * 0.5
		for i in seg:
			var a0 := TAU * i / seg
			var a1 := TAU * (i + 1) / seg
			var d0 := Vector3(0, cos(a0), sin(a0))
			var d1 := Vector3(0, cos(a1), sin(a1))
			var rr := r if i % 2 == 0 else r * 0.975      # tread blocks
			var nrm := (d0 + d1).normalized()
			mb.add_quad(mats.tyre, Vector3(xc - hw, 0, 0) + d0 * rr, Vector3(xc + hw, 0, 0) + d0 * rr,
				Vector3(xc + hw, 0, 0) + d1 * rr, Vector3(xc - hw, 0, 0) + d1 * rr, nrm)
			for s: float in [-1.0, 1.0]:
				var x := xc + hw * s
				var ri := r * 0.66
				mb.add_quad(mats.tyre, Vector3(x, 0, 0) + d0 * rr, Vector3(x, 0, 0) + d1 * rr,
					Vector3(x, 0, 0) + d1 * ri, Vector3(x, 0, 0) + d0 * ri, Vector3(s, 0, 0))
	# rim on the outer face
	var xo := (w * 0.55 + w * 0.5 if dual else w * 0.5) - 0.02
	var rim_r := r * 0.66
	for i in seg:
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		var d0 := Vector3(0, cos(a0), sin(a0))
		var d1 := Vector3(0, cos(a1), sin(a1))
		mb.add_tri(mats.rim, Vector3(xo - 0.03, 0, 0), Vector3(xo - 0.03, 0, 0) + d0 * rim_r, Vector3(xo - 0.03, 0, 0) + d1 * rim_r, Vector3.RIGHT)
	for k in 5:
		var a := TAU * k / 5.0
		var d := Vector3(0, cos(a), sin(a))
		_box(mb, mats.trim, Vector3(xo - 0.01, 0, 0) + d * rim_r * 0.5, Vector3(0.03, rim_r * 0.85, rim_r * 0.16),
			Basis(Vector3.RIGHT, -a))
	_tube(mb, mats.chrome, Vector3(xo - 0.04, 0, 0), Vector3(xo + 0.01, 0, 0), r * 0.16, 8)
	return mb.commit()


## Door mesh builder in hinge-local space: panel from u0 (front, at the hinge) to u1, v0..v1 on
## side x (outer face), window frame `win` (u, v) above it.
static func _door(mats: Dictionary, hinge_u: float, _hinge_x: float, u0: float, u1: float, v0: float, v1: float,
		win: PackedVector2Array, side: float, hinge_v := 0.0) -> MeshBuilder:
	var mb := MeshBuilder.new()
	var t := 0.06
	var xo := side * 0.012
	var xi := -side * t
	var to_local := func(u: float, v: float, x: float) -> Vector3:
		return P(u - hinge_u, v - hinge_v, x)
	# outer skin in paint, inner trim panel in interior grey
	var outer: Vector3 = Vector3.RIGHT * side
	var c: Array[Vector3] = [to_local.call(u1, v0, xo), to_local.call(u0, v0, xo), to_local.call(u0, v1, xo), to_local.call(u1, v1, xo)]
	mb.add_quad(mats.paint, c[0], c[1], c[2], c[3], outer)
	var ci: Array[Vector3] = [to_local.call(u1, v0, xi), to_local.call(u0, v0, xi), to_local.call(u0, v1, xi), to_local.call(u1, v1, xi)]
	mb.add_quad(mats.interior, ci[0], ci[1], ci[2], ci[3], -outer)
	for k in 4:
		var a := c[k]
		var b := c[(k + 1) % 4]
		var ai := ci[k]
		var bi := ci[(k + 1) % 4]
		var mid := (a + b) * 0.5 - (c[0] + c[2]) * 0.5
		mid.x = 0.0
		mb.add_quad(mats.paint, a, b, bi, ai, mid.normalized())
	# handle near the rear edge
	_box(mb, mats.trim, to_local.call(u1 + 0.12, v1 - 0.1, xo + side * 0.015), Vector3(0.03, 0.035, 0.16))
	# window with its frame
	if win.size() >= 3:
		var wl := PackedVector2Array()
		for p in win:
			wl.append(p)
		# no pane of its own: the window is wound down (the body's side glass shows when shut)
		for k in wl.size():
			var a := wl[k]
			var b := wl[(k + 1) % wl.size()]
			var d := (b - a).normalized()
			var o := Vector2(-d.y, d.x) * 0.035
			mb.add_quad(mats.paint, to_local.call(a.x + o.x, a.y + o.y, xo), to_local.call(b.x + o.x, b.y + o.y, xo),
				to_local.call(b.x - o.x, b.y - o.y, xo), to_local.call(a.x - o.x, a.y - o.y, xo), outer)
	# mirror on the door's front corner (GTA cars swing their mirrors with the door)
	_box(mb, mats.trim, to_local.call(u0 - 0.08, v1 + 0.08, side * 0.12), Vector3(0.14, 0.12, 0.07))
	return mb


## Seats, dashboard and steering wheel. seat = driver hip position (u, v, x).
static func _interior(mb: MeshBuilder, mats: Dictionary, seat: Vector3, hw: float, floor_v: float,
		dash_u: float, rear_rows: Array) -> void:
	var u := -seat.z
	for x: float in [seat.x, -seat.x]:
		_ub(mb, mats.interior, u + 0.02, seat.y - 0.08, x, 0.5, 0.14, 0.5)                    # cushion
		_box(mb, mats.interior, P(u - 0.3, seat.y + 0.32, x), Vector3(0.5, 0.7, 0.12), Basis(Vector3.RIGHT, 0.18))
		_ub(mb, mats.interior, u - 0.33, seat.y + 0.78, x, 0.1, 0.18, 0.26)                  # headrest
	for ru: float in rear_rows:
		_ub(mb, mats.interior, ru, seat.y - 0.08, 0.0, 0.5, 0.14, hw * 1.7)
		_box(mb, mats.interior, P(ru - 0.3, seat.y + 0.32, 0.0), Vector3(hw * 1.7, 0.7, 0.12), Basis(Vector3.RIGHT, 0.18))
	_ub(mb, mats.trim, u * 0.5 + dash_u * 0.5 - 0.05, floor_v + 0.02, 0.0, absf(dash_u - u) + 1.2, 0.04, hw * 1.8)  # floor
	_ub(mb, mats.trim, dash_u, seat.y + 0.3, 0.0, 0.35, 0.22, hw * 1.85)                       # dashboard
	# steering wheel where the Driving clip's hands are (0.38 up, 0.31 ahead of the hips)
	var c := P(u + 0.34, seat.y + 0.38, seat.x)
	var tilt := Basis(Vector3.RIGHT, -0.45)
	var pts: Array[Vector3] = []
	for k in 12:
		var a := TAU * k / 12.0
		pts.append(c + tilt * Vector3(cos(a) * 0.19, sin(a) * 0.19, 0))
	for k in 12:
		_tube(mb, mats.trim, pts[k], pts[(k + 1) % 12], 0.018, 5, false)
	_tube(mb, mats.trim, c, P(dash_u, seat.y + 0.3, seat.x), 0.03, 6)


static func _lights_front(mb: MeshBuilder, mats: Dictionary, u: float, v: float, x: float, w: float, h: float, round := false) -> void:
	for s: float in [-1.0, 1.0]:
		if round:
			_tube(mb, mats.head, P(u - 0.03, v, x * s), P(u + 0.015, v, x * s), h * 0.5, 12)
			_tube(mb, mats.chrome, P(u - 0.035, v, x * s), P(u + 0.005, v, x * s), h * 0.58, 12)
		else:
			_ub(mb, mats.head, u, v, x * s, 0.06, h, w)


static func _lights_rear(mb: MeshBuilder, mats: Dictionary, u: float, v: float, x: float, w: float, h: float) -> void:
	for s: float in [-1.0, 1.0]:
		_ub(mb, mats.tail, u, v, x * s, 0.05, h, w)
		_ub(mb, mats.head, u, v - h * 0.5 - 0.04, x * s, 0.05, 0.07, w)    # reversing light


# ------------------------------------------------------------------- models --

## Toyota Dyna-like cab-over flatbed.
static func _dynamo(mb: MeshBuilder, mats: Dictionary, spec: Dictionary) -> Dictionary:
	var hw := 0.98
	var r: float = spec.radius
	var axles: Array = spec.axles
	var vb := 0.62
	# cab: front wheel arch only
	var cab := _arched(1.02, 2.92, vb, [axles[0]], r + 0.08, r, [Vector2(2.95, 0.95), Vector2(2.95, 1.45), Vector2(1.02, 1.45)])
	_extrude(mb, mats.paint, cab, -hw, hw)
	var gh := PackedVector2Array([Vector2(1.04, 1.45), Vector2(2.93, 1.45), Vector2(2.86, 2.28), Vector2(1.1, 2.32)])
	_greenhouse(mb, mats, gh, hw - 0.02, {1: mats.glass, 2: mats.paint, 3: mats.paint}, [2.3, 1.95], 0.1)
	_ub(mb, mats.paint, 1.9, 2.36, 0.0, 1.3, 0.08, hw * 1.7)                     # roof visor
	_ub(mb, mats.trim, 2.98, 0.72, 0.0, 0.16, 0.2, hw * 2.0)                     # bumper
	for k in 4:
		_ub(mb, mats.trim, 2.965, 1.02 + k * 0.09, 0.0, 0.02, 0.04, hw * 1.0)    # grille slats
	_lights_front(mb, mats, 2.98, 0.92, 0.75, 0.26, 0.14)
	_ub2(mb, mats.trim, 2.2, 0.58, hw - 0.12, 0.35, 0.05, 0.3)                   # cab step
	# chassis, fuel tank, mudguards
	_ub(mb, mats.trim, -1.05, 0.66, 0.0, 4.1, 0.22, 0.9)
	_ub(mb, mats.chrome, 0.3, 0.62, -0.62, 0.7, 0.32, 0.32)
	for s: float in [-1.0, 1.0]:
		_ub(mb, mats.trim, axles[1], 0.98, s * 0.81, 1.05, 0.05, 0.46)
	# flatbed with drop sides and headboard
	var deck_u0 := -3.1
	var deck_u1 := 0.94
	_ub(mb, mats.deck, (deck_u0 + deck_u1) * 0.5, 1.02, 0.0, deck_u1 - deck_u0, 0.12, hw * 2.04)
	for s: float in [-1.0, 1.0]:
		_ub(mb, mats.paint, (deck_u0 + deck_u1) * 0.5, 1.31, s * (hw - 0.01), deck_u1 - deck_u0, 0.46, 0.05)
		_ub(mb, mats.trim, (deck_u0 + deck_u1) * 0.5, 1.53, s * (hw - 0.01), deck_u1 - deck_u0, 0.04, 0.07)
		for k in 3:
			_ub(mb, mats.chrome, deck_u0 + 1.0 + k * 1.0, 1.31, s * (hw + 0.02), 0.04, 0.46, 0.02)
	_ub(mb, mats.paint, deck_u0 + 0.02, 1.31, 0.0, 0.05, 0.46, hw * 2.0)            # tailgate
	_ub(mb, mats.trim, deck_u1 - 0.02, 1.6, 0.0, 0.06, 1.0, hw * 2.0)                # headboard
	_ub(mb, mats.trim, -3.15, 0.66, 0.0, 0.1, 0.14, hw * 1.9)                        # rear bar
	_lights_rear(mb, mats, -3.16, 0.82, 0.78, 0.22, 0.1)
	var seat := P(1.72, 1.6, -0.45)
	_interior(mb, mats, seat, hw, 1.36, 2.55, [])
	var doors := {}
	var win := PackedVector2Array([Vector2(1.25, 1.5), Vector2(2.6, 1.5), Vector2(2.6, 2.2), Vector2(1.25, 2.22)])
	doors["DoorL"] = {"hinge": P(2.7, 0, -hw), "mb": _door(mats, 2.7, -hw, 2.7, 1.15, 0.85, 1.45, win, -1.0)}
	doors["DoorR"] = {"hinge": P(2.7, 0, hw), "mb": _door(mats, 2.7, hw, 2.7, 1.15, 0.85, 1.45, win, 1.0)}
	_ub(mb, mats.trim, 1.92, 1.15, -hw - 0.006, 1.5, 0.6, 0.004)       # dark opening behind the door
	return {
		"shapes": [[P(1.98, 1.45, 0), Vector3(hw * 2, 1.7, 1.9)], [P(-1.08, 1.05, 0), Vector3(hw * 2, 0.62, 4.1)]],
		"seat": seat, "door_spot": P(0.95, 0, -hw - 0.6), "engine": P(1.9, 0.95, 0),
		"badges": [[P(-3.135, 1.18, 0.0), 0.0, 0.085]], "doors": doors,
		"half": Vector3(hw, 1.2, 3.05),
	}


## Toyota HiAce-like minibus (the aluguer).
static func _aluguer(mb: MeshBuilder, mats: Dictionary, spec: Dictionary) -> Dictionary:
	var hw := 0.95
	var r: float = spec.radius
	var axles: Array = spec.axles
	var lo := _arched(-2.45, 2.42, 0.42, axles, r + 0.08, r,
		[Vector2(2.46, 0.78), Vector2(2.42, 1.02), Vector2(2.05, 1.12), Vector2(1.72, 1.2), Vector2(-2.45, 1.2)])
	_extrude(mb, mats.paint, lo, -hw, hw)
	var gh := PackedVector2Array([Vector2(-2.43, 1.2), Vector2(1.72, 1.2), Vector2(1.0, 1.98), Vector2(-2.38, 2.02)])
	_greenhouse(mb, mats, gh, hw - 0.02, {1: mats.glass, 2: mats.paint, 3: mats.glass}, [0.82, -0.28, -1.32, -2.3])
	_ub(mb, mats.trim, 2.5, 0.6, 0.0, 0.12, 0.22, hw * 2.0)
	_ub(mb, mats.trim, -2.5, 0.58, 0.0, 0.12, 0.2, hw * 2.0)
	_ub(mb, mats.trim, 2.43, 0.92, 0.0, 0.04, 0.14, 0.9)                          # grille
	_lights_front(mb, mats, 2.43, 0.95, 0.68, 0.34, 0.14)
	_lights_rear(mb, mats, -2.46, 1.0, 0.86, 0.12, 0.32)
	_ub2(mb, mats.trim, -0.05, 0.46, hw - 0.04, 2.0, 0.08, 0.1)                    # side skirts
	# roof rack with the passengers' luggage (aluguers carry it all on top)
	for s: float in [-1.0, 1.0]:
		_tube(mb, mats.chrome, P(0.8, 2.12, s * 0.8), P(-2.2, 2.12, s * 0.8), 0.025, 6)
		for u: float in [0.6, -0.8, -2.0]:
			_tube(mb, mats.chrome, P(u, 2.02, s * 0.8), P(u, 2.12, s * 0.8), 0.02, 5)
	for u: float in [0.5, -0.3, -1.1, -1.9]:
		_tube(mb, mats.chrome, P(u, 2.12, -0.8), P(u, 2.12, 0.8), 0.02, 5)
	_ub(mb, mats.luggage, -0.7, 2.24, 0.25, 0.8, 0.22, 0.95)
	_ub(mb, mats.sack, -1.55, 2.22, -0.3, 0.55, 0.2, 0.6)
	_ub(mb, mats.sack, -0.1, 2.2, -0.45, 0.45, 0.16, 0.4)
	var seat := P(1.0, 1.08, -0.45)
	_interior(mb, mats, seat, hw, 0.5, 1.6, [-0.1, -1.0, -1.85])
	var doors := {}
	var win := PackedVector2Array([Vector2(0.88, 1.24), Vector2(1.64, 1.24), Vector2(1.1, 1.86), Vector2(0.88, 1.88)])
	doors["DoorL"] = {"hinge": P(1.66, 0, -hw), "mb": _door(mats, 1.66, -hw, 1.66, 0.86, 0.5, 1.2, win, -1.0)}
	_ub(mb, mats.trim, 1.26, 0.85, -hw - 0.006, 0.8, 0.7, 0.004)
	# sliding side door on the kerb side
	var swin := PackedVector2Array([Vector2(-0.2, 1.24), Vector2(0.74, 1.24), Vector2(0.74, 1.9), Vector2(-0.2, 1.9)])
	doors["DoorSlide"] = {"hinge": P(0.8, 0, hw), "mb": _door(mats, 0.8, hw, 0.8, -0.24, 0.45, 1.2, swin, 1.0)}
	_strip(mb, mats.trim, Vector2(-0.3, 1.0), Vector2(0.75, 1.0), hw + 0.005, 0.03)   # slide rail
	return {
		"shapes": [[P(0.0, 1.22, 0), Vector3(hw * 2, 1.6, 4.9)]],
		"seat": seat, "door_spot": P(0.6, 0, -hw - 0.55), "engine": P(1.3, 0.75, 0),
		"badges": [[P(-2.465, 0.8, -0.2), 0.0, 0.075]], "doors": doors,
		"half": Vector3(hw, 1.05, 2.45),
	}


## Toyota Hilux-like double cab pickup.
static func _hilo(mb: MeshBuilder, mats: Dictionary, spec: Dictionary) -> Dictionary:
	var hw := 0.93
	var r: float = spec.radius
	var axles: Array = spec.axles
	var lo := _arched(-2.66, 2.62, 0.5, axles, r + 0.09, r,
		[Vector2(2.68, 0.95), Vector2(2.58, 1.08), Vector2(1.05, 1.2), Vector2(-1.32, 1.2), Vector2(-1.36, 0.94), Vector2(-2.66, 0.94)])
	_extrude(mb, mats.paint, lo, -hw, hw)
	var gh := PackedVector2Array([Vector2(-1.3, 1.2), Vector2(1.05, 1.2), Vector2(0.22, 1.8), Vector2(-1.2, 1.82)])
	_greenhouse(mb, mats, gh, hw - 0.07, {1: mats.glass, 2: mats.paint, 3: mats.glass}, [-0.17])
	# bed
	for s: float in [-1.0, 1.0]:
		_ub(mb, mats.paint, -2.0, 1.03, s * (hw - 0.03), 1.3, 0.34, 0.06)
		_ub(mb, mats.trim, -2.0, 1.21, s * (hw - 0.03), 1.32, 0.03, 0.1)
	_ub(mb, mats.paint, -2.63, 1.03, 0.0, 0.06, 0.34, hw * 2.0)                      # tailgate
	_ub(mb, mats.paint, -1.4, 1.03, 0.0, 0.06, 0.34, hw * 2.0)
	_ub(mb, mats.trim, -2.0, 0.87, 0.0, 1.2, 0.02, hw * 1.85)                          # bed liner
	_tube(mb, mats.chrome, P(-1.42, 1.22, -0.8), P(-1.42, 1.62, -0.8), 0.03)           # sports bar
	_tube(mb, mats.chrome, P(-1.42, 1.22, 0.8), P(-1.42, 1.62, 0.8), 0.03)
	_tube(mb, mats.chrome, P(-1.42, 1.62, -0.8), P(-1.42, 1.62, 0.8), 0.03)
	# front and rear
	_ub(mb, mats.chrome, 2.7, 0.62, 0.0, 0.14, 0.24, hw * 2.0)
	_ub(mb, mats.trim, 2.69, 0.9, 0.0, 0.04, 0.2, 1.0)
	_ub(mb, mats.chrome, 2.7, 0.9, 0.0, 0.03, 0.04, 1.02)
	_lights_front(mb, mats, 2.66, 0.97, 0.7, 0.3, 0.12)
	_ub(mb, mats.chrome, -2.72, 0.58, 0.0, 0.12, 0.14, hw * 2.0)
	_lights_rear(mb, mats, -2.67, 1.05, 0.86, 0.1, 0.26)
	_ub2(mb, mats.trim, 0.0, 0.46, hw + 0.02, 2.0, 0.04, 0.14)                          # side steps
	# rear door seams on both sides, front door seam on the right
	for s: float in [-1.0, 1.0]:
		_strip(mb, mats.trim, Vector2(-1.22, 0.55), Vector2(-1.22, 1.2), s * (hw + 0.004), 0.015)
		_ub(mb, mats.trim, -0.55, 1.08, s * (hw + 0.01), 0.14, 0.03, 0.025)
	_strip(mb, mats.trim, Vector2(-0.15, 0.55), Vector2(-0.15, 1.2), hw + 0.004, 0.015)
	_strip(mb, mats.trim, Vector2(0.95, 0.55), Vector2(0.95, 1.2), hw + 0.004, 0.015)
	var seat := P(-0.22, 0.98, -0.4)
	_interior(mb, mats, seat, hw - 0.07, 0.55, 0.6, [-0.95])
	var doors := {}
	var win := PackedVector2Array([Vector2(-0.13, 1.24), Vector2(0.95, 1.24), Vector2(0.3, 1.74), Vector2(-0.13, 1.76)])
	doors["DoorL"] = {"hinge": P(0.97, 0, -hw), "mb": _door(mats, 0.97, -hw, 0.97, -0.15, 0.55, 1.2, win, -1.0)}
	doors["DoorR"] = {"hinge": P(0.97, 0, hw), "mb": _door(mats, 0.97, hw, 0.97, -0.15, 0.55, 1.2, win, 1.0)}
	_ub(mb, mats.trim, 0.41, 0.88, -hw - 0.006, 1.1, 0.62, 0.004)
	return {
		"shapes": [[P(0.0, 0.85, 0), Vector3(hw * 2, 0.7, 5.3)], [P(-0.12, 1.5, 0), Vector3(hw * 1.8, 0.6, 2.3)]],
		"seat": seat, "door_spot": P(-0.45, 0, -hw - 0.55), "engine": P(1.8, 0.8, 0),
		"badges": [[P(-2.665, 0.98, 0.0), 0.0, 0.085]], "doors": doors,
		"half": Vector3(hw, 0.95, 2.7),
	}


## Land Cruiser 70-like wagon: square, snorkel, roof rack, spare wheel on the back.
static func _cruiser(mb: MeshBuilder, mats: Dictionary, spec: Dictionary) -> Dictionary:
	var hw := 0.95
	var r: float = spec.radius
	var axles: Array = spec.axles
	var lo := _arched(-2.45, 2.44, 0.55, axles, r + 0.1, r,
		[Vector2(2.47, 0.95), Vector2(2.42, 1.24), Vector2(0.95, 1.3), Vector2(-2.45, 1.3)])
	_extrude(mb, mats.paint, lo, -hw, hw)
	var gh := PackedVector2Array([Vector2(-2.42, 1.3), Vector2(0.95, 1.3), Vector2(0.72, 1.94), Vector2(-2.38, 1.97)])
	_greenhouse(mb, mats, gh, hw - 0.04, {1: mats.glass, 2: mats.paint, 3: mats.glass}, [-0.12, -1.1, -2.3], 0.1)
	# fender flares
	for ax: float in axles:
		for s: float in [-1.0, 1.0]:
			for k in 6:
				var a0 := lerpf(PI * 0.9, PI * 0.1, k / 6.0)
				var a1 := lerpf(PI * 0.9, PI * 0.1, (k + 1) / 6.0)
				var R := r + 0.12
				_strip(mb, mats.trim, Vector2(ax + R * cos(a0), r + R * sin(a0)), Vector2(ax + R * cos(a1), r + R * sin(a1)),
					s * (hw + 0.01), 0.1)
	# snorkel up the right A-pillar
	_tube(mb, mats.trim, P(1.25, 0.95, hw + 0.06), P(1.0, 1.28, hw + 0.08), 0.055, 8)
	_tube(mb, mats.trim, P(1.0, 1.28, hw + 0.08), P(0.78, 1.95, hw + 0.03), 0.055, 8)
	_ub(mb, mats.trim, 0.82, 2.0, hw + 0.03, 0.22, 0.12, 0.12)
	# roof rack and jerrycans
	for s: float in [-1.0, 1.0]:
		_tube(mb, mats.trim, P(0.6, 2.1, s * 0.85), P(-2.3, 2.1, s * 0.85), 0.025, 6)
		for u: float in [0.5, -0.9, -2.2]:
			_tube(mb, mats.trim, P(u, 1.97, s * 0.85), P(u, 2.1, s * 0.85), 0.02, 5)
	for u: float in [0.4, -0.4, -1.2, -2.0]:
		_tube(mb, mats.trim, P(u, 2.1, -0.85), P(u, 2.1, 0.85), 0.02, 5)
	_ub(mb, mats.jerrycan, -1.9, 2.2, -0.45, 0.45, 0.22, 0.16)
	_ub(mb, mats.jerrycan, -1.9, 2.2, -0.25, 0.45, 0.22, 0.16)
	_ub(mb, mats.sack, -0.9, 2.2, 0.3, 0.9, 0.2, 0.7)
	# front: grille, round lights, bar bumper
	_ub(mb, mats.trim, 2.46, 1.08, 0.0, 0.04, 0.24, 1.0)
	for k in 5:
		_ub(mb, mats.chrome, 2.475, 1.0 + k * 0.045, 0.0, 0.02, 0.015, 0.98)
	_lights_front(mb, mats, 2.46, 1.08, 0.7, 0.2, 0.2, true)
	_ub(mb, mats.trim, 2.56, 0.68, 0.0, 0.16, 0.22, hw * 2.04)
	_ub(mb, mats.trim, -2.52, 0.66, 0.0, 0.12, 0.18, hw * 2.04)
	_lights_rear(mb, mats, -2.46, 0.98, 0.86, 0.1, 0.22)
	# barn-door split on the back
	_ub(mb, mats.trim, -2.452, 1.25, 0.0, 0.01, 1.3, 0.02)
	var seat := P(-0.05, 1.08, -0.42)
	_interior(mb, mats, seat, hw - 0.04, 0.62, 0.72, [-1.0])
	var doors := {}
	var win := PackedVector2Array([Vector2(-0.1, 1.33), Vector2(0.88, 1.33), Vector2(0.72, 1.9), Vector2(-0.1, 1.9)])
	doors["DoorL"] = {"hinge": P(0.92, 0, -hw), "mb": _door(mats, 0.92, -hw, 0.92, -0.14, 0.6, 1.3, win, -1.0)}
	doors["DoorR"] = {"hinge": P(0.92, 0, hw), "mb": _door(mats, 0.92, hw, 0.92, -0.14, 0.6, 1.3, win, 1.0)}
	_ub(mb, mats.trim, 0.39, 0.95, -hw - 0.006, 1.05, 0.68, 0.004)
	for s: float in [-1.0, 1.0]:
		_strip(mb, mats.trim, Vector2(-1.12, 0.6), Vector2(-1.12, 1.3), s * (hw + 0.004), 0.015)
	_strip(mb, mats.trim, Vector2(-0.14, 0.6), Vector2(-0.14, 1.3), hw + 0.004, 0.015)
	return {
		"shapes": [[P(0.0, 1.25, 0), Vector3(hw * 2, 1.4, 4.9)]],
		"seat": seat, "door_spot": P(-0.4, 0, -hw - 0.55), "engine": P(1.7, 0.85, 0),
		"badges": [[P(-2.585, 0.66, 0.0), 0.0, 0.075]], "doors": doors, "spare": P(-2.62, 1.12, 0.0),
		"half": Vector3(hw, 1.05, 2.5),
	}


## Mid-engined supercar after the Italian ones: a low wedge, cab-forward canopy, engine
## cover with louvres behind it, side intakes ahead of the rear wheels, a rear wing, diffuser
## and four tailpipes, slit headlights, scissor doors.
static func _ferrarghini(mb: MeshBuilder, mats: Dictionary, spec: Dictionary) -> Dictionary:
	var hw := 0.88
	var r: float = spec.radius
	var axles: Array = spec.axles
	var lo := _arched(-2.0, 2.0, r, axles, r + 0.03, r,
		[Vector2(2.04, 0.40), Vector2(2.0, 0.5), Vector2(1.7, 0.64), Vector2(0.85, 0.76), Vector2(-0.7, 0.80),
			Vector2(-1.95, 0.86), Vector2(-2.03, 0.78), Vector2(-2.05, 0.42)])
	_extrude(mb, mats.paint, lo, -hw, hw)
	var gh := PackedVector2Array([Vector2(-0.75, 0.80), Vector2(0.85, 0.76), Vector2(0.1, 1.12), Vector2(-0.55, 1.11)])
	_ub2(mb, mats.paint, axles[0], 0.715, hw - 0.14, 0.78, 0.05, 0.26)            # front fender bulges
	_greenhouse(mb, mats, gh, hw - 0.08, {1: mats.glass, 2: mats.paint, 3: mats.glass}, [-0.36], 0.07)
	var deck := func(u: float) -> float:
		return 0.80 + (-0.7 - u) / 1.25 * 0.06
	# engine cover louvres, rear wing on struts
	for k in 6:
		var u := -0.92 - k * 0.17
		_ub(mb, mats.trim, u, deck.call(u) + 0.008, 0.0, 0.06, 0.016, 0.95)
	_ub(mb, mats.trim, -1.84, 1.03, 0.0, 0.34, 0.035, hw * 1.85)
	for s: float in [-1.0, 1.0]:
		_ub(mb, mats.trim, -1.82, 0.95, s * 0.52, 0.14, 0.16, 0.035)
		_ub(mb, mats.trim, -1.84, 1.0, s * hw * 0.92, 0.36, 0.12, 0.02)          # wing end plates
	# nose: splitter, intakes, slit headlights, a black stripe up the bonnet
	_ub(mb, mats.trim, 1.92, 0.22, 0.0, 0.3, 0.05, hw * 2.02)
	_ub(mb, mats.trim, 2.0, 0.32, 0.0, 0.1, 0.12, hw * 1.2)
	_ub2(mb, mats.trim, 1.97, 0.33, 0.62, 0.12, 0.14, 0.42)
	_ub2(mb, mats.head, 1.86, 0.53, 0.6, 0.26, 0.045, 0.34)
	_ub2(mb, mats.trim, 1.86, 0.5, 0.6, 0.27, 0.025, 0.36)
	# sills and side intakes
	_ub2(mb, mats.trim, 0.0, 0.25, hw - 0.03, 1.66, 0.15, 0.1)
	_ub2(mb, mats.trim, -0.6, 0.52, hw + 0.004, 0.42, 0.22, 0.012)
	_ub2(mb, mats.trim, -0.75, 0.86, hw - 0.1, 0.3, 0.08, 0.08)                   # roof-side scoops
	# tail: lights, mesh, diffuser with fins, four tailpipes
	_lights_rear(mb, mats, -2.035, 0.7, 0.6, 0.38, 0.06)
	_ub(mb, mats.trim, -2.04, 0.5, 0.0, 0.03, 0.2, hw * 1.5)
	_ub(mb, mats.trim, -1.88, 0.22, 0.0, 0.34, 0.07, hw * 1.75)
	for k in 5:
		_ub(mb, mats.trim, -1.95, 0.3, -0.5 + k * 0.25, 0.22, 0.12, 0.02)
	for x: float in [-0.26, -0.13, 0.13, 0.26]:
		_tube(mb, mats.chrome, P(-1.98, 0.38, x), P(-2.08, 0.38, x), 0.04, 8)
	var seat := P(-0.12, 0.2, -0.38)       # sitting low: the headrests stay under the roof
	_interior(mb, mats, seat, hw - 0.08, 0.12, 0.5, [])
	var doors := {}
	var win := PackedVector2Array([Vector2(-0.3, 0.8), Vector2(0.72, 0.77), Vector2(0.16, 1.06), Vector2(-0.3, 1.07)])
	# scissor doors: hinged at the front, low on the A-pillar, they swing up (Vehicle.set_door)
	doors["DoorL"] = {"hinge": P(0.8, 0.62, -hw), "mb": _door(mats, 0.8, -hw, 0.8, -0.34, 0.3, 0.77, win, -1.0, 0.62)}
	doors["DoorR"] = {"hinge": P(0.8, 0.62, hw), "mb": _door(mats, 0.8, hw, 0.8, -0.34, 0.3, 0.77, win, 1.0, 0.62)}
	_ub(mb, mats.trim, 0.23, 0.54, -hw - 0.006, 1.1, 0.46, 0.004)
	_ub(mb, mats.trim, 0.23, 0.54, hw + 0.006, 1.1, 0.46, 0.004)
	return {
		"shapes": [[P(0.0, 0.56, 0), Vector3(hw * 2, 0.5, 4.05)], [P(-0.2, 0.95, 0), Vector3(hw * 1.6, 0.3, 1.3)]],
		"seat": seat, "door_spot": P(-0.15, 0, -hw - 0.55), "engine": P(-1.3, 0.6, 0),
		"badges": [[P(-2.06, 0.6, 0.0), 0.0, 0.055]], "doors": doors,
		"half": Vector3(hw, 0.6, 2.05),
	}


## Monster quad: balloon tyres, fenders over each axle, handlebars.
static func _quad(mb: MeshBuilder, mats: Dictionary, _spec: Dictionary) -> Dictionary:
	var hw := 0.66
	var front := PackedVector2Array([Vector2(0.15, 0.9), Vector2(1.18, 0.9), Vector2(1.2, 0.99), Vector2(0.98, 1.07), Vector2(0.3, 1.07)])
	_extrude(mb, mats.paint, front, -hw, hw)
	var rear := PackedVector2Array([Vector2(-1.18, 0.9), Vector2(-0.18, 0.9), Vector2(-0.24, 1.03), Vector2(-1.12, 1.05)])
	_extrude(mb, mats.paint, rear, -hw, hw)
	var tank := PackedVector2Array([Vector2(0.05, 0.85), Vector2(0.5, 0.85), Vector2(0.52, 1.12), Vector2(0.08, 1.16)])
	_extrude(mb, mats.paint, tank, -0.24, 0.24)
	var seat_p := PackedVector2Array([Vector2(-0.85, 1.0), Vector2(0.1, 1.0), Vector2(0.08, 1.15), Vector2(-0.8, 1.13)])
	_extrude(mb, mats.seat, seat_p, -0.21, 0.21)
	_ub(mb, mats.engine, 0.0, 0.62, 0.0, 0.6, 0.4, 0.42)
	_tube(mb, mats.chrome, P(-0.2, 0.62, 0.22), P(-1.0, 0.9, 0.3), 0.045)              # exhaust
	# frame, bumpers, racks
	for s: float in [-1.0, 1.0]:
		_tube(mb, mats.trim, P(1.0, 0.5, s * 0.25), P(-1.0, 0.5, s * 0.25), 0.03, 6)
	_tube(mb, mats.trim, P(1.3, 0.7, -0.35), P(1.3, 0.7, 0.35), 0.035)
	_tube(mb, mats.trim, P(1.3, 0.7, -0.35), P(1.0, 0.5, -0.25), 0.03)
	_tube(mb, mats.trim, P(1.3, 0.7, 0.35), P(1.0, 0.5, 0.25), 0.03)
	for u: float in [0.95, 0.7, -0.75, -1.0]:
		_tube(mb, mats.trim, P(u, 1.1, -0.45), P(u, 1.1, 0.45), 0.02, 5)
	# steering
	_tube(mb, mats.trim, P(0.55, 0.85, 0), P(0.42, 1.25, 0), 0.03)
	_tube(mb, mats.chrome, P(0.4, 1.26, -0.4), P(0.4, 1.26, 0.4), 0.022)
	for s: float in [-1.0, 1.0]:
		_tube(mb, mats.trim, P(0.4, 1.26, s * 0.3), P(0.4, 1.26, s * 0.42), 0.03)
	_lights_front(mb, mats, 1.2, 0.98, 0.3, 0.16, 0.08)
	_lights_rear(mb, mats, -1.18, 0.97, 0.3, 0.1, 0.06)
	var seat := P(-0.28, 1.2, 0.0)
	return {
		"shapes": [[P(0.0, 0.92, 0), Vector3(1.0, 0.5, 2.3)]],
		"seat": seat, "door_spot": P(-0.2, 0, -1.05), "engine": P(0.0, 0.7, 0),
		"badges": [[P(-1.205, 0.92, 0.0), 0.0, 0.06], [P(0.0, 0.66, -0.215), -PI * 0.5, 0.05]],
		"half": Vector3(0.66, 0.6, 1.2), "bars": P(0.4, 1.26, 0),
	}


## KTM EXC-like enduro bike.
static func _bike(mb: MeshBuilder, mats: Dictionary, spec: Dictionary) -> Dictionary:
	var axles: Array = spec.axles
	var r: float = spec.radius
	# frame
	var head := P(0.56, 1.02, 0)
	var pivot := P(-0.22, 0.55, 0)
	_tube(mb, mats.frame, head, pivot + Vector3(0, 0.3, 0), 0.03)
	_tube(mb, mats.frame, head, P(0.3, 0.42, 0), 0.03)
	_tube(mb, mats.frame, P(0.3, 0.42, 0), pivot, 0.03)
	_tube(mb, mats.frame, pivot + Vector3(0, 0.3, 0), P(-0.9, 0.98, 0), 0.022)
	# fork and swingarm
	for s: float in [-1.0, 1.0]:
		_tube(mb, mats.fork, P(0.58, 1.08, s * 0.09), P(axles[0], r, s * 0.09), 0.025)
		_tube(mb, mats.trim, pivot + Vector3(s * 0.08, 0, 0), P(axles[1], r, s * 0.08), 0.025)
	_tube(mb, mats.chrome, P(axles[0], r, -0.1), P(axles[0], r, 0.1), 0.02)
	_tube(mb, mats.chrome, P(axles[1], r, -0.1), P(axles[1], r, 0.1), 0.02)
	_tube(mb, mats.fork, pivot + Vector3(0, 0.05, 0), P(-0.3, 0.95, 0), 0.03)              # shock
	# engine and exhaust
	_ub(mb, mats.engine, 0.05, 0.56, 0.0, 0.5, 0.36, 0.24)
	_ub(mb, mats.engine, 0.12, 0.8, 0.0, 0.22, 0.18, 0.18)
	_tube(mb, mats.chrome, P(0.3, 0.75, 0.05), P(0.28, 0.4, 0.12), 0.025)
	_tube(mb, mats.chrome, P(0.28, 0.4, 0.12), P(-0.3, 0.55, 0.15), 0.028)
	_tube(mb, mats.chrome, P(-0.3, 0.55, 0.15), P(-0.85, 0.92, 0.16), 0.05)
	# plastics: shrouds/tank, seat, fenders, side panels, number plate
	var shroud := PackedVector2Array([Vector2(0.0, 0.84), Vector2(0.5, 0.92), Vector2(0.6, 1.12), Vector2(0.12, 1.08)])
	_extrude(mb, mats.paint, shroud, -0.17, 0.17)
	var seat_p := PackedVector2Array([Vector2(-0.78, 1.0), Vector2(0.2, 1.03), Vector2(0.17, 1.1), Vector2(-0.74, 1.08)])
	_extrude(mb, mats.seat, seat_p, -0.12, 0.12)
	var side := PackedVector2Array([Vector2(-0.82, 0.86), Vector2(-0.2, 0.8), Vector2(-0.2, 1.0), Vector2(-0.8, 1.0)])
	_extrude(mb, mats.white, side, -0.13, 0.13)
	var rfend := PackedVector2Array([Vector2(-1.22, 1.08), Vector2(-0.78, 0.98), Vector2(-0.76, 1.02), Vector2(-1.2, 1.12)])
	_extrude(mb, mats.paint, rfend, -0.1, 0.1)
	var ffend := PackedVector2Array([Vector2(0.55, 0.8), Vector2(1.05, 0.82), Vector2(1.02, 0.86), Vector2(0.6, 0.85)])
	_extrude(mb, mats.paint, ffend, -0.08, 0.08)
	_box(mb, mats.white, P(0.66, 1.08, 0), Vector3(0.26, 0.24, 0.02), Basis(Vector3.RIGHT, -0.35))
	_box(mb, mats.head, P(0.675, 1.08, 0), Vector3(0.1, 0.06, 0.02), Basis(Vector3.RIGHT, -0.35))
	_ub(mb, mats.tail, -1.2, 1.08, 0.0, 0.03, 0.04, 0.08)
	# bars
	_tube(mb, mats.chrome, P(0.54, 1.2, -0.38), P(0.54, 1.2, 0.38), 0.016)
	for s: float in [-1.0, 1.0]:
		_tube(mb, mats.trim, P(0.54, 1.2, s * 0.27), P(0.54, 1.2, s * 0.4), 0.024)
	_tube(mb, mats.trim, P(0.58, 1.08, 0), P(0.54, 1.2, 0), 0.025)
	var seat := P(-0.3, 1.14, 0.0)
	return {
		"shapes": [[P(0.0, 0.8, 0), Vector3(0.36, 0.6, 1.9)]],
		"seat": seat, "door_spot": P(-0.25, 0, -0.85), "engine": P(0.05, 0.55, 0),
		"badges": [[P(-0.5, 0.86, 0.135), PI * 0.5, 0.032], [P(-0.5, 0.86, -0.135), -PI * 0.5, 0.032]],
		"half": Vector3(0.4, 0.7, 1.1), "bars": P(0.54, 1.2, 0),
	}
