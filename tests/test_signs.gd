extends SceneTree
## Checks DevKit.check_signs, the bake-time test that keeps exhibits out of the island signs:
## it must flag a box through a board, an exhibit hiding the board,, a mesh node next to it and a label in front of it,
## and pass a clear layout. The real islands are checked on every bake ("[signs]" lines).
##   godot --headless --script res://tests/test_signs.gd

var failures := 0


func _initialize() -> void:
	var mats := {"metal": StandardMaterial3D.new(), "dev_panel": StandardMaterial3D.new(), "block": StandardMaterial3D.new()}
	# clear: a block behind the board and one beside it
	_case("clear layout", mats, func(mb: MeshBuilder, root: Node3D) -> void:
		LandmarkBuilder._box(mb, mats.block, Vector3(0, 0, -2), Vector3(2, 2, 1), Vector2.RIGHT, false)
		LandmarkBuilder._box(mb, mats.block, Vector3(3, 0, 1.5), Vector3(1, 2, 1), Vector2.RIGHT, false), 0)
	# an exhibit standing in front of the board hides it
	_case("exhibit in front of the board", mats, func(mb: MeshBuilder, root: Node3D) -> void:
		LandmarkBuilder._box(mb, mats.block, Vector3(0, 0, 1.8), Vector3(2, 2.5, 1), Vector2.RIGHT, false), 1)
	# a block through the board
	_case("block through the board", mats, func(mb: MeshBuilder, root: Node3D) -> void:
		LandmarkBuilder._box(mb, mats.block, Vector3(0.5, 0, 0), Vector3(1, 2.5, 1), Vector2.RIGHT, false), 1)
	# a big wall whose corners are all far away but whose face cuts through the sign
	_case("wall face through the sign", mats, func(mb: MeshBuilder, root: Node3D) -> void:
		mb.add_quad(mats.block, Vector3(-6, 0, 0.1), Vector3(6, 0, 0.1), Vector3(6, 5, 0.1), Vector3(-6, 5, 0.1), Vector3.BACK), 1)
	# a mesh node beside a post
	_case("mesh node at a post", mats, func(mb: MeshBuilder, root: Node3D) -> void:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.4, 1, 0.4)
		mi.mesh = bm
		mi.position = Vector3(1.6, 0.5, 0.0)
		root.add_child(mi), 1)
	# a label in front of the board
	_case("label in front", mats, func(mb: MeshBuilder, root: Node3D) -> void:
		DevKit.label(root, Vector3(0, 1.5, 0.2), "in the way", 48, 0.006), 1)
	print("PASS: 0 failure(s)" if failures == 0 else "FAIL: %d failure(s)" % failures)
	quit(1 if failures else 0)


func _case(name: String, mats: Dictionary, add: Callable, expect: int) -> void:
	var mb := MeshBuilder.new()
	var root := Node3D.new()
	DevKit.signs.clear()
	DevKit.plaque(mb, root, mats, Vector3.ZERO, Vector2(0, 1), "TEST", "caption", 3.0, 1.0)
	add.call(mb, root)
	var n := DevKit.check_signs(mb, root, "test")
	var ok := n == 0 if expect == 0 else n >= expect
	if not ok:
		failures += 1
	print("  %s %s (%d clash(es), expected %s)" % ["ok  " if ok else "FAIL", name, n, "0" if expect == 0 else "at least %d" % expect])
	root.free()
