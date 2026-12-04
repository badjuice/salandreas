shader_type spatial;
render_mode diffuse_burley;

// Metric floor for the development islands: thin lines every metre, thick lines every five,
// in world space (so every slab lines up). Lines fade with distance to avoid moire.

uniform vec3 base_color : source_color = vec3(0.62, 0.63, 0.64);
uniform vec3 line_color : source_color = vec3(0.25, 0.26, 0.28);
uniform vec3 major_color : source_color = vec3(0.95, 0.75, 0.15);

varying vec3 wp;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float grid(vec2 p, float spacing, float width) {
	vec2 g = abs(fract(p / spacing - 0.5) - 0.5) * spacing;
	vec2 fw = fwidth(p) * 1.2;
	vec2 l = 1.0 - smoothstep(vec2(width) - fw, vec2(width) + fw, g);
	return max(l.x, l.y);
}

void fragment() {
	// floors use x/z, walls (steep faces) use the other horizontal axis with y
	vec3 n = abs((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec2 p = n.y > 0.7 ? wp.xz : (n.x > n.z ? wp.zy : wp.xy);
	float fade = 1.0 - smoothstep(25.0, 70.0, length(VERTEX));
	float minor = grid(p, 1.0, 0.015) * fade;
	float major = grid(p, 5.0, 0.04);
	vec3 col = mix(base_color, line_color, minor * 0.8);
	col = mix(col, major_color, major * 0.9);
	ALBEDO = col;
	ROUGHNESS = 0.85;
}
