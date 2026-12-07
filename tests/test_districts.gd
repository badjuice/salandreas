extends SceneTree
## Neighbourhoods and street names (tools/districts.py output, baked into LocationInfo).
##   godot --headless --script res://tests/test_districts.gd

var failures := 0


func _initialize() -> void:
	var map := MapData.new()
	map.load_dir("res://data/espargos")
	_check(map.districts.size() >= 6, "%d neighbourhoods" % map.districts.size())
	_check(map.district_mask.size() == map.cols * map.rows, "mask covers the heightmap grid")
	# every land cell of the main town belongs to one
	var missing := 0
	var land := 0
	var counts := {}
	for r in range(0, map.rows, 2):
		for c in range(0, map.cols, 2):
			var h := map.heights[r * map.cols + c]
			var d := map.district_mask[r * map.cols + c]
			var w := map.origin + Vector2(c, r) * map.step
			var on_islet := false
			for isl in map.islands:
				var q: Vector2 = (w - isl.center) / (isl.radii as Vector2)
				on_islet = on_islet or q.length() < 1.3
			if h > map.sea_level + 1.0 and not on_islet:
				land += 1
				if d == 0:
					missing += 1
			if d > 0:
				counts[d] = counts.get(d, 0) + 1
	# the islets are land too but keep their own names
	_check(float(missing) / land < 0.005, "land without a neighbourhood: %d of %d samples" % [missing, land])
	var mean := 0.0
	for d in map.districts:
		mean += d.area
	mean /= map.districts.size()
	for d in map.districts:
		_check(absf(d.area / mean - 1.0) < 0.5, "%s is %.0f %% of the mean size" % [d.name, d.area / mean * 100.0])
	var names := {}
	for d in map.districts:
		names[d.name] = true
	_check(names.size() == map.districts.size(), "neighbourhood names are unique")
	var unnamed := 0
	for r in map.roads:
		if r.name == "":
			unnamed += 1
	_check(unnamed == 0, "every road has a street name (%d without)" % unnamed)
	var info := LocationInfo.build(map)
	for d in map.districts:
		var z := info.zone_at(d.centroid)
		# a centroid can fall outside a crescent-shaped district; it must name *a* district
		_check(names.has(z) or z == "Monte Curral", "zone at the centre of %s: %s" % [d.name, z])
	info.free()
	print("PASS: 0 failure(s)" if failures == 0 else "FAIL: %d failure(s)" % failures)
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1
