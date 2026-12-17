class_name MeshBuilder
extends RefCounted
## Accumulates triangles into one surface per material and builds an ArrayMesh.
## Triangles are given with the normal they should face; winding is fixed automatically
## (Godot treats clockwise-as-seen-by-the-viewer as the front face).

var _surfaces := {}   # Material -> {v, n, uv}
var collision_faces := PackedVector3Array()
## Materials listed here get UVs from world XZ (metres) instead of the given UVs. Overlapping
## pieces (road junctions) then show identical texels, without paying for triplanar mapping.
var planar_uv := {}


func _surf(mat: Material) -> Dictionary:
	if not _surfaces.has(mat):
		_surfaces[mat] = {"v": PackedVector3Array(), "n": PackedVector3Array(), "uv": PackedVector2Array()}
	return _surfaces[mat]


func add_tri(mat: Material, a: Vector3, b: Vector3, c: Vector3, n: Vector3,
		ua := Vector2.ZERO, ub := Vector2.ZERO, uc := Vector2.ZERO, collide := false,
		na := Vector3.ZERO, nb := Vector3.ZERO, nc := Vector3.ZERO) -> void:
	if (b - a).cross(c - a).dot(n) > 0.0:   # counter-clockwise from the front: swap
		var t := b; b = c; c = t
		var tu := ub; ub = uc; uc = tu
		var tn := nb; nb = nc; nc = tn
	if planar_uv.has(mat):
		ua = Vector2(a.x, a.z)
		ub = Vector2(b.x, b.z)
		uc = Vector2(c.x, c.z)
	var s := _surf(mat)
	s.v.append_array([a, b, c])
	if na == Vector3.ZERO:
		s.n.append_array([n, n, n])
	else:
		s.n.append_array([na, nb, nc])
	s.uv.append_array([ua, ub, uc])
	if collide:
		collision_faces.append_array([a, b, c])


## Quad a-b-c-d (in order around the edge).
func add_quad(mat: Material, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3,
		ua := Vector2.ZERO, ub := Vector2.ZERO, uc := Vector2.ZERO, ud := Vector2.ZERO, collide := false) -> void:
	add_tri(mat, a, b, c, n, ua, ub, uc, collide)
	add_tri(mat, a, c, d, n, ua, uc, ud, collide)


func add_collision_quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	collision_faces.append_array([a, b, c, a, c, d])


func is_empty() -> bool:
	return _surfaces.is_empty()


func commit() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for mat in _surfaces:
		var s: Dictionary = _surfaces[mat]
		if s.v.is_empty():
			continue
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = s.v
		arr[Mesh.ARRAY_NORMAL] = s.n
		arr[Mesh.ARRAY_TEX_UV] = s.uv
		# shared corners become one vertex (a grid of quads has a sixth of the vertices)
		var st := SurfaceTool.new()
		st.create_from_arrays(arr)
		st.index()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, st.commit_to_arrays())
		mesh.surface_set_material(mesh.get_surface_count() - 1, mat)
	return mesh


func make_collision_body(name: String, layer := 1) -> StaticBody3D:
	if collision_faces.is_empty():
		return null
	var body := StaticBody3D.new()
	body.name = name
	body.collision_layer = layer
	body.collision_mask = 0
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(collision_faces)
	shape.backface_collision = true
	var cs := CollisionShape3D.new()
	cs.name = "Shape"
	cs.shape = shape
	body.add_child(cs)
	return body
