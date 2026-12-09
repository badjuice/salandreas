class_name WeaponModel
extends RefCounted
## Low-poly gun and pickup meshes, built from boxes and cylinders and merged into one mesh per
## material (a gun is 2-3 draw calls). Gun space: the middle of the grip at the origin, up +Y,
## the barrel along -Z about 5 cm above the grip (the top of the fist). MUZZLE is the barrel tip.

const MUZZLE := {
	"pistol": Vector3(0, 0.052, -0.165),
	"smg": Vector3(0, 0.05, -0.215),
	"assault_rifle": Vector3(0, 0.055, -0.52),
	"lmg": Vector3(0, 0.06, -0.68),
	"sniper": Vector3(0, 0.05, -0.74),
	"boca_bedj_pistol": Vector3(0, 0.055, -0.2),
	"boca_bedj_shotgun": Vector3(0, 0.06, -0.6),
}
## Where the ejection port is (casings fly out of it to the right).
const PORT := {
	"pistol": Vector3(0.016, 0.06, -0.02),
	"smg": Vector3(0.019, 0.055, -0.05),
	"assault_rifle": Vector3(0.022, 0.065, -0.05),
	"lmg": Vector3(0.027, 0.07, -0.06),
	"sniper": Vector3(0.02, 0.06, -0.02),
}

## Calçada stones: hand-cut cubes of white limestone, grey and blue-grey basalt, never quite
## square: ROCK_VARIANTS shapes, each a chipped block of about 9-12 cm.
const ROCK_VARIANTS := 6
const ROCK_COLORS := [Color(0.88, 0.86, 0.8), Color(0.52, 0.52, 0.5), Color(0.36, 0.41, 0.48)]
const ROCK_SIZE := Vector3(0.11, 0.095, 0.115)

static var _cache := {}
static var _mats := {}


static func mat(id: String) -> StandardMaterial3D:
	if _mats.has(id):
		return _mats[id]
	var m := StandardMaterial3D.new()
	match id:
		"metal":
			m.albedo_color = Color(0.09, 0.09, 0.1)
			m.metallic = 0.7
			m.roughness = 0.38
		"plastic":
			m.albedo_color = Color(0.045, 0.045, 0.05)
			m.roughness = 0.75
		"wood":
			m.albedo_color = Color(0.36, 0.19, 0.08)
			m.roughness = 0.6
		"heart":
			m.albedo_color = Color(0.85, 0.05, 0.06)
			m.emission_enabled = true
			m.emission = Color(0.6, 0.02, 0.03)
			m.roughness = 0.35
		"vest":
			m.albedo_color = Color(0.16, 0.24, 0.42)
			m.roughness = 0.8
		"strap":
			m.albedo_color = Color(0.1, 0.12, 0.16)
			m.roughness = 0.8
		"cash":
			m.albedo_color = Color(0.36, 0.6, 0.32)
			m.roughness = 0.9
		"band":
			m.albedo_color = Color(0.92, 0.9, 0.82)
			m.roughness = 0.9
		"glass":
			m.albedo_color = Color(0.2, 0.5, 0.26, 0.7)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.roughness = 0.1
			m.metallic_specular = 0.9
		"fuel":
			m.albedo_color = Color(0.85, 0.45, 0.1)
			m.roughness = 0.3
		"rag":
			m.albedo_color = Color(0.86, 0.8, 0.66)
			m.roughness = 1.0
		"label":
			m.albedo_color = Color(0.9, 0.84, 0.68)
			m.roughness = 0.9
		"olive":
			m.albedo_color = Color(0.26, 0.31, 0.17)
			m.roughness = 0.7
		"stone":
			m.albedo_color = Color(0.9, 0.88, 0.82)
			m.roughness = 0.95
		"darkwood":
			m.albedo_color = Color(0.22, 0.13, 0.07)
			m.roughness = 0.65
		"lens":
			m.albedo_color = Color(0.25, 0.45, 0.7)
			m.metallic = 0.5
			m.roughness = 0.1
		"rubber":
			m.albedo_color = Color(0.05, 0.05, 0.055)
			m.roughness = 0.95
		"brass":
			m.albedo_color = Color(0.78, 0.6, 0.22)
			m.metallic = 0.9
			m.roughness = 0.3
		"rust", "rust_dark":
			# pitted iron: orange-brown rust blotched over dark metal (the Boca Bedj)
			m.albedo_texture = _rust_texture(id == "rust_dark")
			m.uv1_triplanar = true
			m.uv1_scale = Vector3.ONE * 9.0
			m.metallic = 0.3
			m.roughness = 0.92
		"plank":
			# rough-sawn, weathered offcut: grey-brown with a streaky grain
			m.albedo_texture = _grain_texture()
			m.uv1_triplanar = true
			m.uv1_scale = Vector3(4.0, 30.0, 4.0)
			m.roughness = 1.0
		"tape":
			m.albedo_color = Color(0.08, 0.08, 0.09)
			m.roughness = 0.55
		"wire":
			m.albedo_color = Color(0.5, 0.48, 0.44)
			m.metallic = 0.8
			m.roughness = 0.5
		"tube":
			# a strip of old inner tube: the striker's spring
			m.albedo_color = Color(0.55, 0.1, 0.07)
			m.roughness = 0.8
	_mats[id] = m
	return m


## A new MeshInstance3D of `id` (gun, "health", "armor" or "cash"); the mesh is shared.
static func build(id: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = "Model"
	if id == "rock":
		id = "rock_%d" % (randi() % ROCK_VARIANTS)     # every stone its own shape and colour
	if not _cache.has(id):
		_cache[id] = _make(id)
	mi.mesh = _cache[id]
	return mi


static func _make(id: String) -> ArrayMesh:
	if id.begins_with("rock_"):
		return _rock_mesh(int(id.trim_prefix("rock_")))
	var parts: Array = []    # [material id, PrimitiveMesh, Transform3D]
	match id:
		"nightstick":
			# Policía Nacional baton: black, 60 cm, a rubber grip at the hand end and a cap
			parts = [
				["plastic", _cyl(0.016, 0.62), _at_z(0, 0.0, -0.2)],                # shaft
				["rubber", _cyl(0.019, 0.16), _at_z(0, 0.0, 0.02)],                 # grip
				["metal", _cyl(0.021, 0.02), _at_z(0, 0.0, 0.11)],                  # butt cap
				["metal", _cyl(0.018, 0.012), _at_z(0, 0.0, -0.51)],                # tip
			]
		"pistol":
			parts = [
				["metal", _box(0.03, 0.034, 0.2), _at(0, 0.05, -0.065)],           # slide
				["metal", _box(0.027, 0.02, 0.13), _at(0, 0.024, -0.055)],          # frame
				["plastic", _box(0.031, 0.105, 0.046), _at(0, -0.022, 0.014, 14)],  # grip
				["metal", _box(0.008, 0.007, 0.048), _at(0, -0.006, -0.04)],        # trigger guard
				["metal", _box(0.008, 0.026, 0.007), _at(0, 0.004, -0.063)],
				["metal", _box(0.004, 0.018, 0.006), _at(0, 0.008, -0.03)],          # trigger
				["metal", _cyl(0.007, 0.02), _at_z(0, 0.052, -0.163)],              # barrel tip
				["metal", _box(0.006, 0.008, 0.008), _at(0, 0.07, -0.155)],          # front sight
				["metal", _box(0.02, 0.008, 0.008), _at(0, 0.07, 0.025)],            # rear sight
				["plastic", _box(0.033, 0.006, 0.03), _at(0, -0.075, 0.028, 14)],    # magazine base
			]
		"boca_bedj_pistol":
			# a Boca Bedj: a length of pipe on a plank grip, lashed with wire and tape; a nail on
			# a strip of inner tube for the striker, a bent rod for the trigger
			parts = [
				["rust", _cyl(0.012, 0.2), _at_z(0, 0.055, -0.095)],                # barrel pipe
				["rust_dark", _cyl(0.0155, 0.014), _at_z(0, 0.055, -0.193)],        # muzzle collar
				["rust_dark", _cyl(0.017, 0.06), _at_z(0, 0.055, 0.025)],           # breech sleeve
				["rust_dark", _cyl(0.009, 0.012), _at_z(0, 0.055, 0.058)],          # end cap
				["wire", _cyl(0.0135, 0.007), _at_z(0, 0.055, -0.04)],              # wire wraps
				["wire", _cyl(0.0135, 0.007), _at_z(0, 0.055, -0.12)],
				["plank", _box(0.026, 0.022, 0.16), _at(0, 0.032, -0.03)],          # plank under the barrel
				["plank", _box(0.03, 0.11, 0.046), _at(0, -0.022, 0.03, 18)],       # grip
				["tape", _box(0.033, 0.018, 0.049), _at(0, -0.002, 0.027, 18)],     # tape on the grip
				["tape", _box(0.033, 0.014, 0.049), _at(0, -0.05, 0.042, 18)],
				["tape", _box(0.03, 0.03, 0.03), _at(0, 0.045, -0.075)],            # tape lashing the pipe on
				["rust_dark", _cyl(0.0035, 0.05), _at_z(0, 0.068, 0.07)],           # nail striker
				["tube", _box(0.012, 0.006, 0.07), _at(0, 0.076, 0.045)],           # rubber band
				["rust_dark", _box(0.004, 0.026, 0.004), _at(0, 0.006, -0.002)],    # trigger rod
				["rust_dark", _box(0.004, 0.004, 0.05), _at(0, -0.012, -0.012)],    # guard wire
			]
		"boca_bedj_shotgun":
			# the long one: water pipe on a plank stock, three wire lashings, a hinge of bent
			# strap, the same nail-and-inner-tube striker
			parts = [
				["rust", _cyl(0.016, 0.56), _at_z(0, 0.06, -0.31)],                 # barrel pipe
				["rust_dark", _cyl(0.02, 0.018), _at_z(0, 0.06, -0.59)],            # muzzle collar
				["rust_dark", _cyl(0.021, 0.12), _at_z(0, 0.06, 0.0)],              # breech (a bigger pipe)
				["rust_dark", _cyl(0.012, 0.014), _at_z(0, 0.06, 0.066)],           # end cap
				["wire", _cyl(0.0175, 0.008), _at_z(0, 0.06, -0.12)],               # wire lashings
				["wire", _cyl(0.0175, 0.008), _at_z(0, 0.06, -0.27)],
				["wire", _cyl(0.0175, 0.008), _at_z(0, 0.06, -0.44)],
				["plank", _box(0.034, 0.03, 0.42), _at(0, 0.03, -0.2)],             # fore plank
				["plank", _box(0.036, 0.075, 0.3), _at(0, 0.02, 0.22, -6)],         # stock
				["plank", _box(0.032, 0.1, 0.045), _at(0, -0.025, 0.045, 18)],      # grip
				["tape", _box(0.039, 0.05, 0.04), _at(0, 0.045, 0.08)],             # tape at the joint
				["tape", _box(0.035, 0.016, 0.048), _at(0, -0.01, 0.043, 18)],
				["rust_dark", _box(0.04, 0.008, 0.07), _at(0, 0.082, -0.02)],       # hinge strap
				["rust_dark", _cyl(0.004, 0.06), _at_z(0, 0.08, 0.09)],             # nail striker
				["tube", _box(0.014, 0.007, 0.09), _at(0, 0.088, 0.06)],            # inner-tube spring
				["rust_dark", _box(0.004, 0.028, 0.004), _at(0, 0.0, 0.0)],         # trigger rod
				["rust_dark", _box(0.004, 0.004, 0.055), _at(0, -0.018, -0.01)],    # guard wire
			]
		"smg":
			parts = [
				["metal", _box(0.034, 0.05, 0.25), _at(0, 0.05, -0.06)],            # receiver
				["metal", _cyl(0.008, 0.04), _at_z(0, 0.05, -0.2)],                 # barrel stub
				["plastic", _box(0.032, 0.095, 0.046), _at(0, -0.022, 0.0, 6)],     # grip
				["metal", _box(0.022, 0.08, 0.03), _at(0, -0.105, 0.008, 6)],       # magazine out the grip
				["metal", _box(0.008, 0.007, 0.05), _at(0, -0.002, -0.045)],        # trigger guard
				["metal", _box(0.008, 0.03, 0.007), _at(0, 0.008, -0.068)],
				["metal", _box(0.006, 0.014, 0.008), _at(0, 0.082, -0.17)],         # front sight
				["metal", _box(0.016, 0.01, 0.01), _at(0, 0.08, 0.05)],             # rear sight
				["plastic", _box(0.03, 0.02, 0.05), _at(0, 0.03, -0.13)],           # fore grip
				["metal", _box(0.01, 0.012, 0.03), _at(0.02, 0.06, 0.02)],          # cocking knob
			]
		"assault_rifle":
			parts = [
				["metal", _box(0.042, 0.065, 0.34), _at(0, 0.05, -0.05)],           # receiver
				["metal", _cyl(0.009, 0.2), _at_z(0, 0.055, -0.42)],                # barrel
				["darkwood", _box(0.046, 0.05, 0.2), _at(0, 0.048, -0.3)],          # handguard
				["darkwood", _box(0.036, 0.075, 0.26), _at(0, 0.03, 0.24, -8)],     # stock
				["plastic", _box(0.03, 0.095, 0.042), _at(0, -0.03, 0.03, 16)],     # grip
				["metal", _box(0.028, 0.15, 0.05), _at(0, -0.06, -0.12, -18)],      # curved magazine
				["metal", _box(0.006, 0.03, 0.008), _at(0, 0.09, -0.4)],            # front sight
				["metal", _box(0.016, 0.012, 0.02), _at(0, 0.09, 0.07)],            # rear sight
				["metal", _box(0.012, 0.012, 0.03), _at(0.024, 0.07, -0.08)],       # charging handle
				["metal", _box(0.008, 0.007, 0.05), _at(0, -0.006, -0.025)],        # trigger guard
			]
		"lmg":
			parts = [
				["metal", _box(0.05, 0.08, 0.36), _at(0, 0.055, -0.05)],            # receiver
				["metal", _cyl(0.012, 0.42), _at_z(0, 0.06, -0.46)],                # barrel
				["metal", _box(0.05, 0.05, 0.16), _at(0, 0.06, -0.3)],              # heat shield
				["plastic", _box(0.042, 0.085, 0.26), _at(0, 0.035, 0.25, -6)],     # stock
				["plastic", _box(0.032, 0.095, 0.044), _at(0, -0.03, 0.03, 16)],    # grip
				["olive", _box(0.1, 0.11, 0.11), _at(-0.03, -0.035, -0.13)],        # ammo box
				["metal", _box(0.06, 0.02, 0.14), _at(0, 0.11, -0.12)],             # feed cover
				["metal", _box(0.012, 0.02, 0.09), _at(0, 0.13, -0.08)],            # carry handle
				["metal", _box(0.008, 0.2, 0.008), Transform3D(Basis(Vector3.BACK, 0.35), Vector3(0.035, -0.04, -0.55))],  # bipod
				["metal", _box(0.008, 0.2, 0.008), Transform3D(Basis(Vector3.BACK, -0.35), Vector3(-0.035, -0.04, -0.55))],
			]
		"sniper":
			parts = [
				["wood", _box(0.038, 0.06, 0.5), _at(0, 0.035, 0.04)],              # stock and fore-end
				["wood", _box(0.034, 0.1, 0.05), _at(0, -0.02, 0.02, 18)],          # grip
				["wood", _box(0.04, 0.09, 0.16), _at(0, 0.02, 0.3)],                # butt
				["metal", _box(0.036, 0.045, 0.2), _at(0, 0.07, -0.02)],            # action
				["metal", _cyl(0.009, 0.46), _at_z(0, 0.055, -0.5)],                # barrel
				["metal", _cyl(0.019, 0.27), _at_z(0, 0.125, -0.06)],               # scope
				["lens", _cyl(0.02, 0.01), _at_z(0, 0.125, -0.2)],
				["metal", _box(0.012, 0.03, 0.02), _at(0, 0.098, -0.12)],           # scope mounts
				["metal", _box(0.012, 0.03, 0.02), _at(0, 0.098, 0.02)],
				["metal", _box(0.04, 0.012, 0.012), _at(0.03, 0.07, 0.04)],         # bolt handle
				["metal", _box(0.008, 0.007, 0.05), _at(0, -0.004, -0.02)],         # trigger guard
			]
		"grenade":
			parts = [
				["olive", _sphere(0.034), Transform3D(Basis().scaled(Vector3(1, 1.3, 1)), Vector3(0, 0.02, 0))],
				["metal", _cyl(0.014, 0.025), _at(0, 0.07, 0)],                     # fuse head
				["metal", _box(0.008, 0.07, 0.014), _at(0.03, 0.04, 0, 0)],         # lever
				["metal", _cyl(0.012, 0.004), Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3(-0.02, 0.08, 0))],  # pin ring
			]
		"molotov":
			parts = [
				["glass", _cyl(0.034, 0.17), _at(0, 0.03, 0)],
				["fuel", _cyl(0.03, 0.1), _at(0, -0.002, 0)],
				["glass", _cyl(0.013, 0.07), _at(0, 0.15, 0)],
				["rag", _box(0.03, 0.08, 0.03), Transform3D(Basis(Vector3.BACK, 0.3), Vector3(0.01, 0.21, 0))],
			]
		"bottle":
			parts = [
				["glass", _cyl(0.033, 0.17), _at(0, 0.03, 0)],
				["glass", _cyl(0.013, 0.08), _at(0, 0.155, 0)],
				["label", _cyl(0.0345, 0.06), _at(0, 0.03, 0)],
			]
		"rock":
			parts = [
				["stone", _box(0.075, 0.065, 0.08), Transform3D(Basis(Vector3(0.3, 1, 0.2).normalized(), 0.4), Vector3.ZERO)],
			]
		"ring":
			return _ring_mesh()
		"health":
			parts = [
				["heart", _sphere(0.11), _at(-0.075, 0.05, 0)],
				["heart", _sphere(0.11), _at(0.075, 0.05, 0)],
				["heart", _box(0.17, 0.17, 0.1), Transform3D(Basis(Vector3.BACK, PI / 4.0), Vector3(0, -0.04, 0))],
			]
		"armor":
			parts = [
				["vest", _box(0.38, 0.4, 0.13), _at(0, 0, 0)],
				["vest", _box(0.11, 0.12, 0.13), _at(-0.135, 0.25, 0)],             # shoulders
				["vest", _box(0.11, 0.12, 0.13), _at(0.135, 0.25, 0)],
				["strap", _box(0.4, 0.04, 0.14), _at(0, -0.08, 0)],
				["strap", _box(0.4, 0.04, 0.14), _at(0, 0.06, 0)],
				["strap", _box(0.02, 0.36, 0.135), _at(0, 0.0, 0)],
			]
		"cash":
			parts = [
				["cash", _box(0.17, 0.028, 0.075), _at(0, 0, 0)],
				["cash", _box(0.17, 0.028, 0.075), Transform3D(Basis(Vector3.UP, 0.25), Vector3(0.01, 0.03, 0.005))],
				["cash", _box(0.17, 0.028, 0.075), Transform3D(Basis(Vector3.UP, -0.15), Vector3(-0.005, 0.06, 0))],
				["band", _box(0.03, 0.09, 0.08), _at(0, 0.03, 0)],
			]
		"casing":
			parts = [["brass", _cyl(0.0045, 0.02), Transform3D.IDENTITY]]
	var by_mat := {}
	for p in parts:
		if not by_mat.has(p[0]):
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			by_mat[p[0]] = st
		(by_mat[p[0]] as SurfaceTool).append_from(p[1], 0, p[2])
	var mesh := ArrayMesh.new()
	for m in by_mat:
		var st: SurfaceTool = by_mat[m]
		st.commit(mesh)
		mesh.surface_set_material(mesh.get_surface_count() - 1, mat(m))
	return mesh


static var _rust_tex := {}


static func _rust_texture(dark: bool) -> Texture2D:
	if _rust_tex.has(dark):
		return _rust_tex[dark]
	var n := FastNoiseLite.new()
	n.seed = 7 if dark else 3
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = 0.045
	n.fractal_octaves = 5
	var g := Gradient.new()
	if dark:
		g.offsets = PackedFloat32Array([0.0, 0.45, 0.7, 1.0])
		g.colors = PackedColorArray([Color(0.09, 0.08, 0.075), Color(0.16, 0.11, 0.08), Color(0.32, 0.15, 0.06), Color(0.45, 0.22, 0.08)])
	else:
		g.offsets = PackedFloat32Array([0.0, 0.35, 0.55, 0.75, 1.0])
		g.colors = PackedColorArray([Color(0.14, 0.12, 0.11), Color(0.3, 0.15, 0.07), Color(0.5, 0.24, 0.08), Color(0.64, 0.33, 0.11), Color(0.42, 0.2, 0.08)])
	var t := NoiseTexture2D.new()
	t.width = 128
	t.height = 128
	t.seamless = true
	t.noise = n
	t.color_ramp = g
	_rust_tex[dark] = t
	return t


static var _grain: Texture2D


static func _grain_texture() -> Texture2D:
	if _grain:
		return _grain
	var n := FastNoiseLite.new()
	n.seed = 11
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = 0.06
	n.fractal_octaves = 4
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.4, 0.7, 1.0])
	g.colors = PackedColorArray([Color(0.2, 0.15, 0.1), Color(0.33, 0.25, 0.17), Color(0.42, 0.34, 0.25), Color(0.5, 0.44, 0.36)])
	var t := NoiseTexture2D.new()
	t.width = 128
	t.height = 128
	t.seamless = true
	t.noise = n
	t.color_ramp = g
	_grain = t
	return t


## A flat neon ring broken into dashes (so its turning shows), 1 m across: the pickups' rings
## on the ground (Vice City), coloured by the Pickup.
static func _ring_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r0 := 0.46
	var r1 := 0.5
	var dashes := 8
	var steps := 5
	for d in dashes:
		var a0 := TAU * d / dashes
		var span := TAU / dashes * 0.7
		for k in steps:
			var t0 := a0 + span * k / steps
			var t1 := a0 + span * (k + 1) / steps
			var p := [Vector3(cos(t0) * r0, 0, sin(t0) * r0), Vector3(cos(t0) * r1, 0, sin(t0) * r1),
				Vector3(cos(t1) * r1, 0, sin(t1) * r1), Vector3(cos(t1) * r0, 0, sin(t1) * r0)]
			for i in [0, 1, 2, 0, 2, 3]:
				st.set_normal(Vector3.UP)
				st.add_vertex(p[i])
	return st.commit()


## An irregular stone: a box whose corners are pulled in or out and chipped off (each corner
## becomes a small triangle), flat shaded, in one of the three calçada colours.
static func _rock_mesh(v: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 9100 + v * 37
	var h := ROCK_SIZE * 0.5 * Vector3(rng.randf_range(0.85, 1.15), rng.randf_range(0.8, 1.1), rng.randf_range(0.85, 1.15))
	# the 8 corners, jittered
	var c := []
	for i in 8:
		var sx := -1.0 if i & 1 == 0 else 1.0
		var sy := -1.0 if i & 2 == 0 else 1.0
		var sz := -1.0 if i & 4 == 0 else 1.0
		c.append(Vector3(sx * h.x, sy * h.y, sz * h.z) * rng.randf_range(0.8, 1.08)
			+ Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * 0.008)
	# chip every corner: 3 points pulled back along its edges
	var chip := []      # chip[i] = {axis: point}
	for i in 8:
		var pts := {}
		for axis in 3:
			var j: int = i ^ (1 << axis)
			pts[axis] = (c[i] as Vector3).lerp(c[j], rng.randf_range(0.12, 0.3))
		chip.append(pts)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var col: Color = ROCK_COLORS[v % ROCK_COLORS.size()]
	col = col.lerp(Color(col.r * 0.9, col.g * 0.9, col.b * 0.92), rng.randf())
	st.set_color(col)
	var center := Vector3.ZERO
	var tri := func(a: Vector3, b: Vector3, d: Vector3) -> void:
		# wind outwards
		var n := (b - a).cross(d - a)
		if n.dot((a + b + d) / 3.0 - center) < 0.0:
			var t := b
			b = d
			d = t
		st.add_vertex(a)
		st.add_vertex(b)
		st.add_vertex(d)
	# corner triangles
	for i in 8:
		tri.call(chip[i][0], chip[i][1], chip[i][2])
	# faces: each of the 6 faces is an octagon of the chipped corners' points on that face
	for axis in 3:
		for sgn in [0, 1]:
			var corners := []
			for i in 8:
				if ((i >> axis) & 1) == sgn:
					corners.append(i)
			# order the 4 corners round the face
			var o1 := (axis + 1) % 3
			var o2 := (axis + 2) % 3
			var ring := []
			for k in [[0, 0], [1, 0], [1, 1], [0, 1]]:
				for i: int in corners:
					if ((i >> o1) & 1) == k[0] and ((i >> o2) & 1) == k[1]:
						ring.append(i)
			var poly := []
			for n in 4:
				var i: int = ring[n]
				var nxt: int = ring[(n + 1) % 4]
				var prv: int = ring[(n + 3) % 4]
				# from the edge towards the previous corner, then towards the next one
				var ax_prev := _axis_between(i, prv)
				var ax_next := _axis_between(i, nxt)
				poly.append(chip[i][ax_prev])
				poly.append(chip[i][ax_next])
			var mid := Vector3.ZERO
			for p: Vector3 in poly:
				mid += p
			mid /= poly.size()
			for n in poly.size():
				tri.call(mid, poly[n], poly[(n + 1) % poly.size()])
	st.generate_normals()
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.92
	st.set_material(m)
	return st.commit()


static func _axis_between(a: int, b: int) -> int:
	var d := a ^ b
	return 0 if d == 1 else (1 if d == 2 else 2)


static func _box(x: float, y: float, z: float) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = Vector3(x, y, z)
	return b


static func _cyl(r: float, h: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = h
	c.radial_segments = 8
	c.rings = 1
	return c


static func _sphere(r: float) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = 12
	s.rings = 6
	return s


## Placed at x, y, z, tilted `rake` degrees back (a grip leaning towards the shooter).
static func _at(x: float, y: float, z: float, rake := 0.0) -> Transform3D:
	return Transform3D(Basis(Vector3.RIGHT, -deg_to_rad(rake)), Vector3(x, y, z))


## A cylinder lying along Z (a barrel).
static func _at_z(x: float, y: float, z: float) -> Transform3D:
	return Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(x, y, z))
