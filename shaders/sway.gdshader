shader_type spatial;
render_mode cull_disabled, diffuse_burley;

// Plants that move in the water (algae, sea grass) or in the wind: the mesh bends with its
// height above the instance origin. Colour varies per instance (from its world position).

uniform vec3 albedo : source_color = vec3(0.25, 0.45, 0.2);
uniform vec3 albedo_alt : source_color = vec3(0.4, 0.42, 0.15);
uniform float strength = 0.25;
uniform float speed = 1.0;
uniform float wavelength = 6.0;

varying float variation;
varying float height;
uniform float tip_height = 1.0;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	float t = TIME * speed + dot(origin.xz, vec2(1.0 / wavelength, 0.7 / wavelength)) * 6.2831;
	height = clamp(VERTEX.y / tip_height, 0.0, 1.0);
	float bend = VERTEX.y * VERTEX.y * strength;
	VERTEX.x += sin(t) * bend;
	VERTEX.z += cos(t * 0.8 + 1.3) * bend * 0.6;
	variation = fract(sin(dot(origin.xz, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	ALBEDO = mix(albedo, albedo_alt, variation) * (0.7 + 0.45 * height);
	ROUGHNESS = 0.8;
}
