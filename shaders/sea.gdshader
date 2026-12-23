shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_disabled, diffuse_burley, specular_schlick_ggx;

// Sea surface: a few travelling sine waves (vertex displacement close to the island, normals
// everywhere), shallow-water colour and transparency from the terrain heights (no depth buffer
// read, so it works the same on the Mobile renderer), foam where the water gets very shallow.

uniform sampler2D heightmap : filter_linear, repeat_disable;   // terrain heights (RF)
uniform vec2 map_origin = vec2(-464.0, -461.0);   // world XZ of heightmap texel centre (0, 0)
uniform vec2 map_size = vec2(928.0, 922.0);       // world size spanned by texel centres
uniform vec2 map_texels = vec2(465.0, 462.0);
uniform float sea_level = 0.0;
global uniform float sea_time;   // the waves' clock, shared with SeaWaves (GDScript) so floating things ride them
uniform float wave_height = 0.22;
uniform float wave_speed = 1.0;
uniform float wave_fade_start = -150.0;   // displacement fades out at the fine grid's edge: metres
uniform float wave_fade_end = 48.0;       // outside the rectangle island_center +- wave_half
uniform vec2 island_center = vec2(0.0, 0.0);
uniform vec2 wave_half = vec2(700.0, 700.0);
// the whole island round the core (8 m): heights where the core's map has none
uniform sampler2D base_heightmap : filter_linear, repeat_disable;
uniform vec2 base_origin = vec2(0.0);
uniform vec2 base_size = vec2(1.0);
uniform vec2 base_texels = vec2(2.0);
uniform bool has_base = false;
uniform sampler2D ripple_noise : hint_normal, filter_linear_mipmap, repeat_enable;

uniform vec3 deep_color : source_color = vec3(0.03, 0.22, 0.38);
uniform vec3 shallow_color : source_color = vec3(0.10, 0.62, 0.66);
uniform vec3 foam_color : source_color = vec3(0.95, 0.97, 0.97);

varying vec3 world_pos;
varying float wave_amp;

// (direction, wavelength, relative amplitude)
const vec4 WAVES[4] = vec4[](vec4(0.8, 0.6, 23.0, 1.0), vec4(-0.3, 0.95, 14.0, 0.6),
	vec4(0.95, -0.3, 9.0, 0.35), vec4(-0.7, -0.7, 5.5, 0.2));

float terrain_h(vec2 xz) {
	vec2 rel = (xz - map_origin) / map_size;
	if (has_base && (rel.x < 0.0 || rel.y < 0.0 || rel.x > 1.0 || rel.y > 1.0)) {
		vec2 buv = ((xz - base_origin) / base_size * (base_texels - 1.0) + 0.5) / base_texels;
		return texture(base_heightmap, clamp(buv, vec2(0.5) / base_texels, vec2(1.0) - vec2(0.5) / base_texels)).r;
	}
	// off the map: the (deep, flat) sea bed at the heightmap edge continues
	vec2 uv = ((xz - map_origin) / map_size * (map_texels - 1.0) + 0.5) / map_texels;
	return texture(heightmap, clamp(uv, vec2(0.5) / map_texels, vec2(1.0) - vec2(0.5) / map_texels)).r;
}

// height and gradient of the wave sum at xz
vec3 waves(vec2 xz, float t) {
	float h = 0.0;
	vec2 g = vec2(0.0);
	for (int i = 0; i < 4; i++) {
		vec2 d = normalize(WAVES[i].xy);
		float k = TAU / WAVES[i].z;
		float c = sqrt(9.81 / k);          // deep-water phase speed
		float ph = k * (dot(d, xz) - c * t);
		float a = WAVES[i].w;
		h += a * sin(ph);
		g += a * k * cos(ph) * d;
	}
	return vec3(h, g) / 2.15;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float depth = sea_level - terrain_h(world_pos.xz);
	vec2 out_d = abs(world_pos.xz - island_center) - wave_half;
	float far = 1.0 - smoothstep(wave_fade_start, wave_fade_end, max(out_d.x, out_d.y));
	// waves calm down in very shallow water so they don't climb up the beach
	wave_amp = wave_height * far * (0.35 + 0.65 * smoothstep(0.0, 2.5, depth));
	vec3 w = waves(world_pos.xz, sea_time * wave_speed);
	VERTEX.y += w.x * wave_amp;
	world_pos.y += w.x * wave_amp;
}

void fragment() {
	float t = sea_time * wave_speed;
	float depth = sea_level - terrain_h(world_pos.xz);
	vec3 w = waves(world_pos.xz, t);
	// fine detail aliases into moire far away: fade it out with distance
	float dist = length(VERTEX);
	float detail = 1.0 - smoothstep(120.0, 700.0, dist);
	float amp = max(wave_amp, wave_height * 0.5) * mix(0.25, 1.0, detail);
	vec3 n = normalize(vec3(-w.y * amp, 1.0, -w.z * amp));
	// small ripples: two scrolling normal maps
	vec3 r1 = texture(ripple_noise, world_pos.xz / 14.0 + vec2(0.02, 0.013) * t).xyz * 2.0 - 1.0;
	vec3 r2 = texture(ripple_noise, world_pos.xz / 5.0 - vec2(0.031, 0.017) * t).xyz * 2.0 - 1.0;
	n = normalize(n + vec3(r1.x + r2.x * 0.6 * detail, 0.0, r1.y + r2.y * 0.6 * detail) * 0.18 * mix(0.4, 1.0, detail));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);

	float shallow = 1.0 - smoothstep(0.0, 6.0, depth);
	vec3 col = mix(deep_color, shallow_color, shallow);
	// foam band at the waterline, broken up by the ripples
	float foam = (1.0 - smoothstep(0.0, 0.45 + 0.25 * sin(t * 1.3 + world_pos.x * 0.15), depth))
		* smoothstep(0.35, 0.6, r2.x * 0.5 + 0.5 + 0.25);
	col = mix(col, foam_color, clamp(foam, 0.0, 1.0) * 0.85);
	ALBEDO = col;
	ROUGHNESS = mix(0.06, 0.5, foam);
	SPECULAR = 0.6;
	ALPHA = clamp(mix(0.45, 0.93, smoothstep(0.0, 8.0, depth)) + foam * 0.5, 0.0, 1.0);
	if (!FRONT_FACING) {
		// seen from below (diving): a bright, rippling ceiling
		NORMAL = -NORMAL;
		ALBEDO = mix(deep_color, shallow_color, 0.6) * 0.9;
		ROUGHNESS = 0.2;
		ALPHA = 0.8;
	}
}
