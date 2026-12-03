shader_type spatial;
render_mode cull_back;

// Placeholder terrain look for Sal: sand / dry dirt by large noise, rock on slopes,
// green where the map marks green areas. All procedural, no image textures needed.

uniform sampler2D noise_large : filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_detail : filter_linear_mipmap, repeat_enable;
uniform sampler2D green_mask : filter_linear, repeat_disable;
uniform sampler2D coast_mask : filter_linear, repeat_disable;
uniform float sea_level = 0.0;
uniform vec2 map_origin = vec2(-464.5, -461.5);
uniform vec2 map_size = vec2(930.0, 924.0);

uniform vec3 sand_color : source_color = vec3(0.80, 0.68, 0.50);
uniform vec3 dirt_color : source_color = vec3(0.60, 0.45, 0.32);
uniform vec3 rock_color : source_color = vec3(0.42, 0.36, 0.31);
uniform vec3 grass_color : source_color = vec3(0.45, 0.52, 0.26);
uniform float green_strength : hint_range(0.0, 1.0) = 0.85;
uniform vec3 beach_color : source_color = vec3(0.93, 0.85, 0.66);
uniform vec3 wet_sand_color : source_color = vec3(0.62, 0.53, 0.40);
uniform vec3 sea_bed_color : source_color = vec3(0.55, 0.60, 0.52);

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float n_large = texture(noise_large, world_pos.xz / 80.0).r;
	float n_mid = texture(noise_detail, world_pos.xz / 6.0).r;
	float n_fine = texture(noise_detail, world_pos.xz / 0.8 + vec2(0.37, 0.71)).r;

	vec3 col = mix(sand_color, dirt_color, smoothstep(0.38, 0.72, n_large));
	col *= 0.86 + 0.28 * n_mid;
	col *= 0.92 + 0.16 * n_fine;

	// beaches: pale sand seaward of the ring road, darker wet sand at the waterline, the sea bed
	// below it (seen through the water)
	vec2 muv = (world_pos.xz - map_origin) / map_size;
	float coast = texture(coast_mask, muv).r;
	float y = world_pos.y - sea_level;
	float beach = coast * (1.0 - smoothstep(2.2, 4.5, y));
	col = mix(col, beach_color * (0.9 + 0.12 * n_mid) * (0.96 + 0.08 * n_fine), beach);
	col = mix(col, wet_sand_color * (0.92 + 0.12 * n_mid), coast * (1.0 - smoothstep(0.05, 0.45, y)));
	col = mix(col, sea_bed_color * (0.8 + 0.3 * n_large), coast * smoothstep(-0.4, -2.5, y));

	float slope = 1.0 - clamp(world_normal.y, 0.0, 1.0);
	col = mix(col, rock_color * (0.8 + 0.4 * n_mid), smoothstep(0.07, 0.22, slope));

	float g = texture(green_mask, muv).r;
	col = mix(col, grass_color * (0.75 + 0.5 * n_mid), g * green_strength);

	ALBEDO = col;
	ROUGHNESS = 0.95;
	SPECULAR = 0.2;
}
