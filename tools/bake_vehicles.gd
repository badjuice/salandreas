extends SceneTree
## Builds the vehicle scenes (scripts/vehicles/vehicle_model.gd) and their materials:
##   godot --headless --script res://tools/bake_vehicles.gd
## Writes scenes/vehicles/<id>.scn and assets/materials/veh_*.tres.

const MAT_DIR := "res://assets/materials"
const OUT_DIR := "res://scenes/vehicles"


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var mats := _materials()
	for id: String in VehicleCatalog.IDS:
		var veh := VehicleModel.build(id, mats)
		_set_owner(veh, veh)
		var packed := PackedScene.new()
		var err := packed.pack(veh)
		if err == OK:
			err = ResourceSaver.save(packed, VehicleCatalog.scene_path(id), ResourceSaver.FLAG_COMPRESS)
		veh.free()
		if err != OK:
			push_error("could not save %s: %s" % [id, error_string(err)])
			quit(1)
			return
		print("[vehicles] %s" % VehicleCatalog.scene_path(id))
	quit(0)


func _materials() -> Dictionary:
	var m := {}
	m.paint = _std("veh_paint", Color.WHITE, 0.35, 0.25)
	m.paint.clearcoat_enabled = true
	m.paint.clearcoat = 0.6
	m.glass = _std("veh_glass", Color(0.22, 0.29, 0.34, 0.55), 0.05, 0.3)
	m.glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.tyre = _std("veh_tyre", Color(0.07, 0.07, 0.075), 0.92, 0.0)
	m.rim = _std("veh_rim", Color(0.72, 0.73, 0.75), 0.3, 0.8)
	m.trim = _std("veh_trim", Color(0.09, 0.09, 0.10), 0.7, 0.0)
	m.chrome = _std("veh_chrome", Color(0.86, 0.87, 0.9), 0.12, 1.0)
	m.badge = _std("veh_badge", Color(0.10, 0.10, 0.11), 0.25, 0.7)
	m.head = _std("veh_head", Color(0.95, 0.94, 0.86), 0.1, 0.0)
	m.head.emission_enabled = true
	m.head.emission = Color(1.0, 0.95, 0.8)
	m.head.emission_energy_multiplier = 0.25
	m.tail = _std("veh_tail", Color(0.6, 0.03, 0.03), 0.2, 0.0)
	m.tail.emission_enabled = true
	m.tail.emission = Color(1.0, 0.05, 0.02)
	m.tail.emission_energy_multiplier = 0.0
	m.interior = _std("veh_interior", Color(0.17, 0.17, 0.18), 0.85, 0.0)
	m.deck = _std("veh_deck", Color(0.42, 0.33, 0.24), 0.9, 0.0)
	m.luggage = _std("veh_luggage", Color(0.36, 0.42, 0.30), 0.9, 0.0)
	m.sack = _std("veh_sack", Color(0.62, 0.52, 0.36), 0.95, 0.0)
	m.jerrycan = _std("veh_jerrycan", Color(0.26, 0.32, 0.18), 0.6, 0.1)
	m.seat = _std("veh_seat", Color(0.05, 0.05, 0.05), 0.75, 0.0)
	m.engine = _std("veh_engine", Color(0.25, 0.26, 0.28), 0.5, 0.6)
	m.frame = _std("veh_frame", Color(0.95, 0.40, 0.03), 0.4, 0.3)
	m.fork = _std("veh_fork", Color(0.85, 0.55, 0.12), 0.25, 0.9)
	m.white = _std("veh_white", Color(0.94, 0.94, 0.94), 0.45, 0.0)
	# double-sided: no hole where a face ends up pointing inwards (cheap, only 12 vehicles)
	for k: String in ["paint", "trim", "interior", "deck", "seat", "frame", "white", "chrome", "rim", "tyre"]:
		(m[k] as StandardMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED
	# save again now that glass, paint and lights are set up
	for k in m:
		ResourceSaver.save(m[k], (m[k] as Resource).resource_path)
	return m


func _std(name: String, col: Color, rough: float, metal: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.resource_name = name
	mat.albedo_color = col
	mat.roughness = rough
	mat.metallic = metal
	var path := MAT_DIR.path_join(name + ".tres")
	if ResourceSaver.save(mat, path) == OK:
		mat.take_over_path(path)
	return mat


func _set_owner(node: Node, owner: Node) -> void:
	for child in node.get_children():
		child.owner = owner
		_set_owner(child, owner)
