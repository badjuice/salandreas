class_name CharacterSkin
extends RefCounted
## Colours the UAL mannequin by body part. The mesh has two surfaces, M_Main (the body) and
## M_Joints (the ball joints): the body gets a shader that picks a colour per vertex from the
## bone that drives it most (one colour per part: head, torso, hips, upper arms, forearms,
## hands, thighs, shins, feet), the joints get a plain material (grey in the coloured skin).
##   apply(model, "classic")      the original look (removes the override)
##   apply(model, "colours")      the player's coloured skin: red, blue, green, yellow, orange,
##                                purple... with grey joints
##   apply_outfit(model, rng)     pedestrians: shirt, trousers, skin tone, shoes

const PARTS := ["head", "torso", "hips", "upper_arm", "forearm", "hand", "thigh", "shin", "foot"]
const SKINS := {
	"colours": {"head": Color(0.98, 0.80, 0.18), "torso": Color(0.86, 0.16, 0.14), "hips": Color(0.50, 0.24, 0.70),
		"upper_arm": Color(0.14, 0.40, 0.86), "forearm": Color(0.16, 0.66, 0.30), "hand": Color(0.98, 0.55, 0.10),
		"thigh": Color(0.14, 0.40, 0.86), "shin": Color(0.16, 0.66, 0.30), "foot": Color(0.98, 0.55, 0.10),
		"joints": Color(0.45, 0.46, 0.48)},
}
const SKIN_TONES := [Color(0.36, 0.22, 0.14), Color(0.48, 0.31, 0.20), Color(0.60, 0.42, 0.29), Color(0.28, 0.17, 0.11),
	Color(0.70, 0.52, 0.38)]
const SHIRTS := [Color(0.92, 0.92, 0.90), Color(0.10, 0.30, 0.62), Color(0.75, 0.15, 0.13), Color(0.12, 0.45, 0.30),
	Color(0.95, 0.75, 0.20), Color(0.20, 0.20, 0.22), Color(0.95, 0.50, 0.15), Color(0.35, 0.65, 0.85), Color(0.85, 0.45, 0.60)]
const TROUSERS := [Color(0.16, 0.22, 0.36), Color(0.12, 0.12, 0.13), Color(0.55, 0.48, 0.36), Color(0.30, 0.34, 0.28),
	Color(0.40, 0.42, 0.46)]
const SHOES := [Color(0.08, 0.08, 0.08), Color(0.92, 0.92, 0.92), Color(0.35, 0.22, 0.12)]

const SHADER := """
shader_type spatial;
render_mode cull_back;
uniform vec4 part_colors[96];
uniform float roughness_v = 0.55;
varying flat vec4 v_col;
void vertex() {
	int b = int(BONE_INDICES.x);
	float w = BONE_WEIGHTS.x;
	if (BONE_WEIGHTS.y > w) { b = int(BONE_INDICES.y); w = BONE_WEIGHTS.y; }
	if (BONE_WEIGHTS.z > w) { b = int(BONE_INDICES.z); w = BONE_WEIGHTS.z; }
	if (BONE_WEIGHTS.w > w) { b = int(BONE_INDICES.w); }
	v_col = part_colors[clamp(b, 0, 95)];
}
void fragment() {
	ALBEDO = v_col.rgb;
	ROUGHNESS = roughness_v;
}
"""

static var _shader: Shader


## The part a bone belongs to (by rigify DEF- name).
static func part_of(bone: String) -> String:
	if "head" in bone or "neck" in bone:
		return "head"
	if "spine" in bone or "shoulder" in bone:
		return "torso"
	if "hips" in bone:
		return "hips"
	if "upper_arm" in bone:
		return "upper_arm"
	if "forearm" in bone:
		return "forearm"
	if "hand" in bone or "f_" in bone or "thumb" in bone:
		return "hand"
	if "thigh" in bone:
		return "thigh"
	if "shin" in bone:
		return "shin"
	if "foot" in bone or "toe" in bone:
		return "foot"
	return "torso"


static func _mesh_instance(model: Node) -> MeshInstance3D:
	for n in model.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.skin != null and mi.mesh and mi.mesh.get_surface_count() >= 2:
			return mi
	return null


static func apply(model: Node, skin: String) -> void:
	var mi := _mesh_instance(model)
	if mi == null:
		return
	if not SKINS.has(skin):
		for s in mi.mesh.get_surface_count():
			mi.set_surface_override_material(s, null)
		return
	_paint(mi, SKINS[skin])


## Random everyday clothes for a pedestrian (never the player's colours).
static func apply_outfit(model: Node, rng: RandomNumberGenerator) -> void:
	var mi := _mesh_instance(model)
	if mi == null:
		return
	var tone: Color = SKIN_TONES[rng.randi() % SKIN_TONES.size()]
	var shirt: Color = SHIRTS[rng.randi() % SHIRTS.size()]
	var pants: Color = TROUSERS[rng.randi() % TROUSERS.size()]
	var short_sleeves := rng.randf() < 0.6
	var shorts := rng.randf() < 0.35
	_paint(mi, {"head": tone, "torso": shirt, "hips": pants, "upper_arm": tone if short_sleeves and rng.randf() < 0.3 else shirt,
		"forearm": tone if short_sleeves else shirt, "hand": tone, "thigh": pants, "shin": tone if shorts else pants,
		"foot": SHOES[rng.randi() % SHOES.size()], "joints": tone.darkened(0.15)})


## Policía Nacional: light blue shirt, navy trousers, black boots.
static func apply_police(model: Node, rng: RandomNumberGenerator) -> void:
	var mi := _mesh_instance(model)
	if mi == null:
		return
	var tone: Color = SKIN_TONES[rng.randi() % SKIN_TONES.size()]
	var shirt := Color(0.55, 0.68, 0.86)
	var navy := Color(0.08, 0.12, 0.26)
	_paint(mi, {"head": tone, "torso": shirt, "hips": navy, "upper_arm": shirt, "forearm": tone,
		"hand": tone, "thigh": navy, "shin": navy, "foot": Color(0.05, 0.05, 0.05), "joints": tone.darkened(0.15)})


static func _paint(mi: MeshInstance3D, colors: Dictionary) -> void:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SHADER
	var skel := mi.get_node_or_null(mi.skeleton) as Skeleton3D
	var arr := PackedColorArray()
	arr.resize(96)
	arr.fill(colors.get("torso", Color.WHITE))
	var skin := mi.skin
	for i in mini(skin.get_bind_count(), 96):
		var name := String(skin.get_bind_name(i))
		if name == "" and skel:
			var bi := skin.get_bind_bone(i)
			name = skel.get_bone_name(bi) if bi >= 0 else ""
		arr[i] = colors.get(part_of(name), Color.WHITE)
	var body := ShaderMaterial.new()
	body.shader = _shader
	body.set_shader_parameter("part_colors", arr)
	var joints := StandardMaterial3D.new()
	joints.albedo_color = colors.get("joints", Color(0.45, 0.46, 0.48))
	joints.roughness = 0.45
	for s in mi.mesh.get_surface_count():
		var m := mi.mesh.surface_get_material(s)
		var is_joints := m != null and "Joint" in m.resource_name
		mi.set_surface_override_material(s, joints if is_joints else body)
