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
	for i in n:
		var o := i * 12
		var t := transforms
		mm.set_instance_transform(i, Transform3D(
			Vector3(t[o], t[o + 1], t[o + 2]), Vector3(t[o + 3], t[o + 4], t[o + 5]),
			Vector3(t[o + 6], t[o + 7], t[o + 8]), Vector3(t[o + 9], t[o + 10], t[o + 11])))
		if mm.use_custom_data:
			mm.set_instance_custom_data(i, Color(custom[i * 4], custom[i * 4 + 1], custom[i * 4 + 2], custom[i * 4 + 3]))
	multimesh = mm


static func pack(xforms: Array, center: Vector3) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for xf: Transform3D in xforms:
		var o := xf.origin - center
		out.append_array([xf.basis.x.x, xf.basis.x.y, xf.basis.x.z, xf.basis.y.x, xf.basis.y.y, xf.basis.y.z,
			xf.basis.z.x, xf.basis.z.y, xf.basis.z.z, o.x, o.y, o.z])
	return out
