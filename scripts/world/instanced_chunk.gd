class_name InstancedChunk
extends MultiMeshInstance3D
## A MultiMeshInstance3D that rebuilds its MultiMesh from saved data on load.
## (The headless bake runs with a dummy renderer that keeps no MultiMesh buffers, so the
## transforms are stored here as plain data instead of inside the MultiMesh.)

@export var instance_mesh: Mesh
## 12 floats per instance: basis x, y, z columns then origin, relative to this node.
@export var transforms := PackedFloat32Array()
## Optional: 4 floats per instance, passed to the shader as INSTANCE_CUSTOM.
@export var custom := PackedFloat32Array()


func _ready() -> void:
	var n := transforms.size() / 12
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = not custom.is_empty()
	mm.mesh = instance_mesh
	mm.instance_count = n
	# one buffer upload instead of a call per instance: rows of the 3x4 matrix, then custom
	var stride := 16 if mm.use_custom_data else 12
	var buf := PackedFloat32Array()
	buf.resize(n * stride)
	var t := transforms
	for i in n:
		var o := i * 12
		var d := i * stride
		buf[d] = t[o]; buf[d + 1] = t[o + 3]; buf[d + 2] = t[o + 6]; buf[d + 3] = t[o + 9]
		buf[d + 4] = t[o + 1]; buf[d + 5] = t[o + 4]; buf[d + 6] = t[o + 7]; buf[d + 7] = t[o + 10]
		buf[d + 8] = t[o + 2]; buf[d + 9] = t[o + 5]; buf[d + 10] = t[o + 8]; buf[d + 11] = t[o + 11]
		if mm.use_custom_data:
			buf[d + 12] = custom[i * 4]; buf[d + 13] = custom[i * 4 + 1]
			buf[d + 14] = custom[i * 4 + 2]; buf[d + 15] = custom[i * 4 + 3]
	if n > 0:
		mm.buffer = buf
	multimesh = mm
	# the game never saves the world again: drop the second copy (the bake runs headless and
	# keeps it, it is what gets saved)
	if DisplayServer.get_name() != "headless":
		transforms = PackedFloat32Array()
		custom = PackedFloat32Array()


static func pack(xforms: Array, center: Vector3) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for xf: Transform3D in xforms:
		var o := xf.origin - center
		out.append_array([xf.basis.x.x, xf.basis.x.y, xf.basis.x.z, xf.basis.y.x, xf.basis.y.y, xf.basis.y.z,
			xf.basis.z.x, xf.basis.z.y, xf.basis.z.z, o.x, o.y, o.z])
	return out
