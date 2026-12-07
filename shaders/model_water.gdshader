shader_type spatial;
render_mode blend_mix, cull_back, depth_draw_opaque, specular_schlick_ggx;
// Water for the museum miniatures (the town model at 1:60 and the boat tank): small ripples
// that move, glints, a fresnel edge and some see-through, so it reads as water, not a sheet.

uniform vec3 shallow : source_color = vec3(0.18, 0.62, 0.66);
uniform vec3 deep : source_color = vec3(0.04, 0.22, 0.38);
uniform float ripple_scale = 3.0;
uniform float speed = 0.35;

float wave(vec2 p, vec2 d, float f, float t) {
	return sin(dot(p, d) * f + t);
}

vec2 slope(vec2 p, float t) {
	vec2 g = vec2(0.0);
	vec2 ds[4] = vec2[](vec2(1.0, 0.2), vec2(-0.3, 1.0), vec2(0.7, -0.7), vec2(-0.9, -0.4));
	float fs[4] = float[](1.0, 1.7, 2.9, 4.3);
	for (int i = 0; i < 4; i++) {
		vec2 d = normalize(ds[i]);
		float f = fs[i] * ripple_scale;
		g += d * f * cos(dot(p, d) * f + t * (1.0 + float(i) * 0.6)) / (fs[i] * fs[i]);
	}
	return g * 0.035;
}

void fragment() {
	vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float t = TIME * speed * 6.0;
	vec2 s = slope(wp.xz, t);
	vec3 n_world = normalize(vec3(-s.x, 1.0, -s.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(n_world, 0.0)).xyz);
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	float mixv = 0.5 + 0.5 * sin(wp.x * 0.9 + wp.z * 0.6 + TIME * 0.2);
	ALBEDO = mix(shallow, deep, 0.55 + 0.25 * mixv);
	ROUGHNESS = 0.05;
	METALLIC = 0.0;
	SPECULAR = 0.7;
	ALPHA = clamp(0.72 + fres * 0.28, 0.0, 1.0);
	EMISSION = vec3(0.02, 0.05, 0.06) + fres * vec3(0.08, 0.1, 0.12);
}
