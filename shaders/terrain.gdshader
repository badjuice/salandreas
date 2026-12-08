shader_type spatial;
render_mode cull_back;

// Placeholder terrain look for Sal: sand / dry dirt by large noise, rock on slopes,
// green where the map marks green areas. All procedural, no image textures needed.

uniform sampler2D noise_large : filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_detail : filter_linear_mipmap, repeat_enable;
uniform sampler2D green_mask : filter_linear, repeat_disable;
uniform sampler2D coast_mask : filter_linear, repeat_disable;
uniform sampler2D rock_mask : filter_linear, repeat_disable;
uniform float sea_level = 0.0;
uniform vec2 map_origin = vec2(-464.5, -461.5);
uniform vec2 map_size = vec2(930.0, 924.0);

uniform vec3 sand_color : source_color = vec3(0.80, 0.68, 0.50);
uniform vec3 dirt_color : source_color = vec3(0.60, 0.45, 0.32);
uniform vec3 rock_color : source_color = vec3(0.42, 0.36, 0.31);
// volcanic rock of Morro Curral: dark basalt, rusty scoria, grey strata
uniform vec3 basalt_color : source_color = vec3(0.24, 0.22, 0.21);
uniform vec3 scoria_color : source_color = vec3(0.47, 0.27, 0.19);
uniform vec3 strata_color : source_color = vec3(0.55, 0.53, 0.50);
// loose volcanic ground on the mountain (instead of sand / dirt)
uniform vec3 gravel_grey : source_color = vec3(0.46, 0.41, 0.37);
uniform vec3 gravel_red : source_color = vec3(0.53, 0.36, 0.28);
uniform vec3 grass_color : source_color = vec3(0.45, 0.52, 0.26);
uniform float green_strength : hint_range(0.0, 1.0) = 0.85;
// patches of grassy ground out in the open (irregular blobs, not only where grass models
// stand): olive-green to straw, with a fine tufty grain
uniform vec3 patch_green : source_color = vec3(0.40, 0.49, 0.19);
uniform vec3 patch_straw : source_color = vec3(0.60, 0.57, 0.30);
uniform float patch_amount : hint_range(0.0, 1.0) = 0.92;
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
	// sea bed: pale sand with ripple marks, darker weedy patches in deeper water
	float ripple = sin(dot(world_pos.xz, vec2(0.9, 0.45)) * 2.6 + n_mid * 5.0) * 0.5 + 0.5;
	vec3 bed = mix(beach_color * 0.92, sea_bed_color, smoothstep(-1.0, -7.0, y) * 0.7);
	bed *= (0.85 + 0.15 * ripple) * (0.85 + 0.3 * n_large);
	bed = mix(bed, sea_bed_color * vec3(0.7, 0.85, 0.65), smoothstep(0.55, 0.75, n_large) * smoothstep(-2.0, -5.0, y) * 0.6);
	col = mix(col, bed, coast * smoothstep(-0.4, -2.5, y));

	float slope = 1.0 - clamp(world_normal.y, 0.0, 1.0);
	float rocky = texture(rock_mask, muv).r;
	// rock colour: plain rock in town, volcanic tones on the mountain
	vec3 volcanic = mix(basalt_color, scoria_color, smoothstep(0.35, 0.65, n_large));
	float strata = smoothstep(0.6, 0.95, sin(world_pos.y * 1.3 + n_large * 9.0 + n_mid * 2.0) * 0.5 + 0.5);
	volcanic = mix(volcanic, strata_color, strata * 0.22 * smoothstep(0.3, 0.6, n_large));
	vec3 rock = mix(rock_color, volcanic, rocky) * (0.78 + 0.4 * n_mid) * (0.94 + 0.12 * n_fine);
	// steep ground is rock everywhere; on the mountain ledges are scree (patchy rock)
	// mountain ground: grey / reddish volcanic gravel with darker scree patches
	vec3 gravel = mix(gravel_grey, gravel_red, smoothstep(0.3, 0.7, n_large + (n_mid - 0.5) * 0.4));
	gravel *= (0.82 + 0.3 * n_mid) * (0.9 + 0.2 * n_fine);
	gravel = mix(gravel, rock * 0.9, 0.45 * smoothstep(0.45, 0.75, n_mid));
	col = mix(col, gravel, rocky * 0.92);
	col = mix(col, rock, smoothstep(0.07, 0.22, slope));

	// grassy patches: a coarse blob noise, its edge broken up by the finer one; none on beaches,
	// rock, the mountain's gravel or near the sea
	float n_patch = texture(noise_large, world_pos.xz / 37.0 + vec2(0.53, 0.19)).r;
	float edge = n_patch + (n_mid - 0.5) * 0.22 + (n_fine - 0.5) * 0.08;
	float patch_mask = smoothstep(0.57, 0.63, edge);
	patch_mask *= (1.0 - beach) * (1.0 - rocky) * (1.0 - smoothstep(0.05, 0.16, slope));
	patch_mask *= smoothstep(2.5, 4.0, y);
	float tuft = texture(noise_detail, world_pos.xz * vec2(3.1, 2.3) + vec2(0.11, 0.83)).r;
	vec3 grassy = mix(patch_straw, patch_green, smoothstep(0.3, 0.75, n_large * 0.6 + n_mid * 0.6));
	grassy *= (0.72 + 0.5 * tuft) * (0.9 + 0.2 * n_fine);
	// thinner towards the rim: sand showing through
	float thin = smoothstep(0.57, 0.7, edge);
	col = mix(col, grassy, patch_mask * patch_amount * mix(0.55, 1.0, thin) * step(0.32, tuft + thin * 0.5));

	float g = texture(green_mask, muv).r;
	col = mix(col, grass_color * (0.75 + 0.5 * n_mid), g * green_strength);

	ALBEDO = col;
	ROUGHNESS = 0.95;
	SPECULAR = 0.2;
}
