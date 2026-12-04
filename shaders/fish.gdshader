shader_type spatial;
render_mode cull_disabled, diffuse_burley;

// Schools of fish without any CPU work: every instance circles its school centre (the
// instance origin). INSTANCE_CUSTOM = (orbit radius, speed m/s, phase, colour index 0..1).
// The fish model points along -Z; its tail (+Z) wiggles.

uniform vec3 color_a : source_color = vec3(0.85, 0.75, 0.25);   // yellow
uniform vec3 color_b : source_color = vec3(0.25, 0.45, 0.75);   // blue
uniform vec3 color_c : source_color = vec3(0.75, 0.78, 0.80);   // silver
uniform vec3 color_d : source_color = vec3(0.85, 0.35, 0.25);   // red

varying vec3 tint;

void vertex() {
	vec4 c = INSTANCE_CUSTOM;
	float r = max(c.x, 0.5);
	float ang = c.z + TIME * c.y / r;
	// tail wiggle grows towards the tail
	float tail = max(VERTEX.z, 0.0);
	vec3 v = VERTEX;
	v.x += sin(TIME * (7.0 + c.y * 2.0) + c.z * 5.0) * tail * 0.35;
	// heading: tangent of the circle (counter-clockwise seen from above)
	float heading = -ang;
	mat3 rot = mat3(vec3(cos(heading), 0.0, -sin(heading)), vec3(0.0, 1.0, 0.0), vec3(sin(heading), 0.0, cos(heading)));
	vec3 offset = vec3(cos(ang) * r, sin(ang * 2.3 + c.z) * 0.4, sin(ang) * r);
	VERTEX = rot * v + offset;
	NORMAL = rot * NORMAL;
	float k = c.w * 4.0;
	tint = k < 1.0 ? color_a : (k < 2.0 ? color_b : (k < 3.0 ? color_c : color_d));
}

void fragment() {
	// darker back, pale belly
	ALBEDO = tint * mix(0.55, 1.15, clamp(0.5 - NORMAL.y * 0.5, 0.0, 1.0));
	ROUGHNESS = 0.35;
	SPECULAR = 0.6;
}
