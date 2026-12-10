shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled;
// An air bubble: a billboarded ring with a glint (instances of a MultiMesh, scaled per bubble).

void vertex() {
	float s = length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * s, INV_VIEW_MATRIX[1] * s, INV_VIEW_MATRIX[2] * s, MODEL_MATRIX[3]);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float d = length(p);
	if (d > 1.0) discard;
	float ring = smoothstep(0.6, 0.92, d) * (1.0 - smoothstep(0.92, 1.0, d));
	float glint = 1.0 - smoothstep(0.0, 0.28, length(p - vec2(-0.35, -0.35)));
	ALBEDO = vec3(0.85, 0.95, 1.0);
	ALPHA = clamp(ring * 0.75 + glint * 0.9 + 0.08, 0.0, 1.0);
}
