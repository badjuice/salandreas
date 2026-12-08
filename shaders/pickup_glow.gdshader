shader_type spatial;
// Vice City pickup glow: a flat quad on the ground with soft neon rings and a faint fill,
// added on top of whatever is under it. rings = 2 (weapons, health, armour) or 1 (cash).
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;

uniform vec4 color : source_color = vec4(0.2, 0.85, 1.0, 1.0);
uniform float rings = 2.0;
uniform float strength = 1.0;

float band(float r, float at, float w) {
	float d = (r - at) / w;
	return exp(-d * d);
}

void fragment() {
	float r = length(UV - 0.5) * 2.0;          // 0 in the middle, 1 at the quad's edge
	float g;
	if (rings > 1.5) {
		g = band(r, 0.86, 0.055) + 0.85 * band(r, 0.55, 0.05);
	} else {
		g = 0.8 * band(r, 0.7, 0.06);
	}
	// a soft glow round and inside the rings
	g += 0.22 * band(r, 0.7, 0.32) + 0.08 * (1.0 - smoothstep(0.0, 0.9, r));
	g *= 1.0 - smoothstep(0.94, 1.0, r);
	ALBEDO = color.rgb * g * strength * 1.6;
	ALPHA = clamp(g * strength, 0.0, 1.0);
}
