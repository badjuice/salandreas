shader_type spatial;
// Vice City pickup ring: a quad round the item that always faces the camera, with one soft
// neon ring (at `radius`, 1 = the quad's edge) and a faint glow, added on top of the scene.
// A pickup has two of these blinking in turn (one steady one under cash).
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;

uniform vec4 color : source_color = vec4(0.2, 0.85, 1.0, 1.0);
uniform float radius = 0.8;
uniform float width = 0.06;
uniform float strength = 1.0;
uniform float fill = 0.34;        // colour inside the ring
uniform float halo = 0.35;        // soft glow either side of the ring

void vertex() {
	// billboard: keep the node's position and scale, turn the quad to face the camera
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
		vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0), vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
		vec4(0.0, 0.0, 0.0, 1.0));
}

float band(float r, float at, float w) {
	float d = (r - at) / w;
	return exp(-d * d);
}

void fragment() {
	float r = length(UV - 0.5) * 2.0;          // 0 in the middle, 1 at the quad's edge
	float core = band(r, radius, width);
	float glow = halo * band(r, radius, width * 5.0);
	// a tinted disc inside the ring, a little stronger towards the ring
	float inside = fill * (1.0 - smoothstep(radius - width, radius, r)) * (0.55 + 0.45 * smoothstep(0.0, radius, r));
	float g = (core + glow + inside) * (1.0 - smoothstep(0.94, 1.0, r));
	// the ring's core goes over 1 so the environment's glow (bloom) catches it
	vec3 c = color.rgb * (glow + inside) + mix(color.rgb, vec3(1.0), 0.35) * core * 2.4;
	ALBEDO = c * strength * (1.0 - smoothstep(0.94, 1.0, r));
	ALPHA = clamp(g * strength, 0.0, 1.0);
}
