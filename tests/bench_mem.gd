extends SceneTree
## Memory and render load of the whole world, to plan streaming.
##   godot --display-driver x11 --resolution 1600x900 --script res://tests/bench_mem.gd

func _rss() -> float:
	for l in FileAccess.get_file_as_string("/proc/self/status").split("\n"):
		if l.begins_with("VmRSS"):
			return float(l.get_slice(":", 1).replace("kB", "").strip_edges()) / 1024.0
	return 0.0

func _initialize() -> void:
	TrafficManager.in_scripts = true
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	_run.call_deferred()

func _run() -> void:
	print("MEM start rss %.0f MB" % _rss())
	var t := Time.get_ticks_msec()
	print("MEM static at start %.0f MB" % (OS.get_static_memory_usage() / 1e6))
	var ps: PackedScene = load("res://scenes/world/espargos.scn")
	print("MEM static after loading the world scene file %.0f MB" % (OS.get_static_memory_usage() / 1e6))
	var probe := ps.instantiate()
	print("MEM static after one extra instance %.0f MB" % (OS.get_static_memory_usage() / 1e6))
	probe.free()
	var main: Node3D = load("res://scenes/main.tscn").instantiate()
	print("MEM static after main instantiate %.0f MB" % (OS.get_static_memory_usage() / 1e6))
	if OS.get_environment("BENCH_NO_COLLISION") == "1":
		for b in main.find_children("*", "StaticBody3D", true, false):
			b.free()
		print("MEM collision stripped")
	root.add_child(main)
	await process_frame
	print("MEM static right after entering the tree %.0f MB" % (OS.get_static_memory_usage() / 1e6))
	(main.get_node("Player") as Player).use_device_input = false
	for i in 120:
		await process_frame
	ps = null
	await process_frame
	print("MEM static after dropping the scene file %.0f MB, cached: %s" % [OS.get_static_memory_usage() / 1e6, ResourceLoader.has_cached("res://scenes/world/espargos.scn")])
	print("MEM loaded in %d ms, rss %.0f MB, static %.0f MB, video %.0f MB, textures %.0f MB, buffers %.0f MB" % [
		Time.get_ticks_msec() - t, _rss(), OS.get_static_memory_usage() / 1e6,
		Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1e6,
		Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1e6,
		Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / 1e6])
	print("MEM nodes %d, objects %d, draw calls %d, primitives %d, fps %.0f" % [
		Performance.get_monitor(Performance.OBJECT_NODE_COUNT), Performance.get_monitor(Performance.OBJECT_COUNT),
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME), Performance.get_monitor(Performance.TIME_FPS)])
	var world: Node = main
	for n in main.find_children("*", "", true, false):
		if n.scene_file_path.ends_with("espargos.scn"):
			world = n
			break
	print("MEM world node: ", world.name)
	var hist := {}
	var veg := {}
	for n in world.find_children("*", "", true, false):
		hist[n.get_class()] = hist.get(n.get_class(), 0) + 1
		var top := String(world.get_path_to(n)).get_slice("/", 0)
		if top == "Vegetation":
			var key := String(world.get_path_to(n)).get_slice("/", 1).rstrip("0123456789_-")
			veg[key + " " + n.get_class()] = veg.get(key + " " + n.get_class(), 0) + 1
	for k in hist:
		if hist[k] > 300:
			print("MEM class %-24s %6d" % [k, hist[k]])
	for k in veg:
		if veg[k] > 100:
			print("MEM veg %-34s %6d" % [k, veg[k]])
	var faces := {}
	for cs in world.find_children("*", "CollisionShape3D", true, false):
		var sh: Shape3D = (cs as CollisionShape3D).shape
		var top := String(world.get_path_to(cs)).get_slice("/", 0)
		if sh is ConcavePolygonShape3D:
			faces[top] = faces.get(top, 0) + (sh as ConcavePolygonShape3D).get_faces().size() / 3
	for k in faces:
		print("MEM collision tris %-20s %8d" % [k, faces[k]])
	var dev := world.get_node_or_null("DevIslands")
	if dev:
		_parts(dev)
	_seen.clear()
	_parts(world)
	quit()


var _seen := {}


func _parts(world: Node) -> void:
	var counts := {}
	for c in world.get_children():
		var n := [0, 0]
		var stack: Array[Node] = [c]
		while stack:
			var x: Node = stack.pop_back()
			n[0] += 1
			if x is MultiMeshInstance3D and (x as MultiMeshInstance3D).multimesh and (x as MultiMeshInstance3D).multimesh.mesh:
				var mm: Mesh = (x as MultiMeshInstance3D).multimesh.mesh
				if not _seen.has(mm.get_rid()):
					_seen[mm.get_rid()] = true
					for s in mm.get_surface_count():
						n[1] += (mm.surface_get_arrays(s)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
			if x is MeshInstance3D and (x as MeshInstance3D).mesh:
				var m: Mesh = (x as MeshInstance3D).mesh
				var fresh := not _seen.has(m.get_rid())
				_seen[m.get_rid()] = true
				for s in (m.get_surface_count() if fresh else 0):
					n[1] += (m.surface_get_arrays(s)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
			stack.append_array(x.get_children())
		counts[c.name] = n
	var keys := counts.keys()
	keys.sort_custom(func(a, b): return counts[a][1] > counts[b][1])
	for k in keys.slice(0, 15):
		print("MEM part %-28s nodes %6d  verts %8d" % [str(world.name) + "/" + str(k), counts[k][0], counts[k][1]])
