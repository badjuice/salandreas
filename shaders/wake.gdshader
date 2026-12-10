shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled;
// The foamy wake behind a swimmer: a ribbon on the waves (built each frame by SwimFx).
// UV.x = across (0..1), UV.y = age (0 new .. 1 gone); COLOR.a = strength (the stroke rate).

uniform vec3 foam : source_color = vec3(0.96, 0.98, 0.98);
varying vec3 wp;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float across = abs(UV.x * 2.0 - 1.0);          // 0 in the middle, 1 at the edges
	float age = UV.y;
	// churned water right behind the swimmer, then two spreading foam lines (a V)
	float churn = (1.0 - smoothstep(0.0, 0.35, age)) * (1.0 - smoothstep(0.3, 1.0, across));
	float lines = smoothstep(0.45, 0.85, across) * (1.0 - smoothstep(0.85, 1.0, across));
	float n = noise(wp.xz * 7.0) * 0.6 + noise(wp.xz * 19.0) * 0.4;
	float a = max(churn, lines * 0.85) * smoothstep(0.25, 0.65, n + 0.2 - age * 0.25);
	a *= (1.0 - smoothstep(0.4, 1.0, age)) * smoothstep(0.0, 0.04, age + 0.02);
	ALBEDO = foam;
	ALPHA = clamp(a * COLOR.a * 0.8, 0.0, 1.0);
}
