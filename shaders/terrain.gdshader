shader_type spatial;
render_mode cull_back;

// Placeholder terrain look for Sal: sand / dry dirt by large noise, rock on slopes,
// green where the map marks green areas. All procedural, no image textures needed.

uniform sampler2D noise_large : filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_detail : filter_linear_mipmap, repeat_enable;
uniform sampler2D green_mask : filter_linear, repeat_disable;
uniform sampler2D coast_mask : filter_linear, repeat_disable;
uniform sampler2D rock_mask : filter_linear, repeat_disable;
// OpenStreetMap land cover (tools/osm_ground.py); black (none) when the map has no OSM data
//   a: R sand · G scrub, groves · B bare rock, scree · A quarry, landfill
//   b: R salt pans · G farmland · B wetland, pools · A shingle
uniform sampler2D landcover_a : filter_linear, repeat_disable, hint_default_black;
uniform sampler2D landcover_b : filter_linear, repeat_disable, hint_default_black;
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
uniform vec3 dune_color : source_color = vec3(0.88, 0.76, 0.54);
uniform vec3 scrub_color : source_color = vec3(0.40, 0.40, 0.27);
uniform vec3 bare_rock_color : source_color = vec3(0.47, 0.42, 0.37);
// photo texture for the bare stony plains (Poly Haven "Dry Ground Rocks", CC0); white = none
uniform sampler2D bare_rock_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform float bare_rock_tile = 3.0;   // metres per texture tile up close
uniform vec3 quarry_color : source_color = vec3(0.74, 0.70, 0.62);
uniform vec3 salt_color : source_color = vec3(0.94, 0.91, 0.89);
uniform vec3 salt_pink : source_color = vec3(0.90, 0.74, 0.74);
uniform vec3 farm_color : source_color = vec3(0.50, 0.37, 0.26);
uniform vec3 wetland_color : source_color = vec3(0.33, 0.33, 0.27);
uniform vec3 shingle_color : source_color = vec3(0.60, 0.58, 0.54);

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

	// --- OpenStreetMap land cover ------------------------------------------------------
	vec4 lca = texture(landcover_a, muv);
	vec4 lcb = texture(landcover_b, muv);
	// broken edges: the masks are 2 m cells, real patches fray into the ground round them
	float fray = (n_mid - 0.5) * 0.5 + (n_fine - 0.5) * 0.2;
	lca = clamp((lca - 0.5 + fray) * 2.5 + 0.5, 0.0, 1.0) * step(0.02, lca);
	lcb = clamp((lcb - 0.5 + fray) * 2.5 + 0.5, 0.0, 1.0) * step(0.02, lcb);
	// sand: pale, with wind ripples
	float wind = sin(dot(world_pos.xz, vec2(0.55, 0.83)) * 3.1 + n_mid * 6.0) * 0.5 + 0.5;
	col = mix(col, dune_color * (0.9 + 0.1 * wind) * (0.94 + 0.1 * n_fine), lca.r);
	// scrub: dark tussocks scattered on dry ground
	float tussock = smoothstep(0.55, 0.7, texture(noise_detail, world_pos.xz / 1.7 + vec2(0.3, 0.6)).r);
	col = mix(col, mix(col * 0.95, scrub_color * (0.8 + 0.3 * n_fine), tussock * 0.85), lca.g);
	// bare rock: grey-brown slabs with dark cracks
	float crack = smoothstep(0.47, 0.5, n_mid) * (1.0 - smoothstep(0.5, 0.53, n_mid));
	// two scales of the photo, the far one turned, blended by noise so the tiling doesn't show
	vec2 ruv = world_pos.xz / bare_rock_tile;
	vec3 rock_a = texture(bare_rock_tex, ruv).rgb;
	vec3 rock_b = texture(bare_rock_tex, mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * ruv / 3.7 + vec2(0.31, 0.17)).rgb;
	vec3 rock_photo = mix(rock_a, rock_b, smoothstep(0.3, 0.7, n_mid) * 0.6 + 0.2);
	// keep the plain's colour from far off, the photo's detail up close; big patches lighter/darker
	vec3 rock_plain = bare_rock_color * (0.8 + 0.35 * n_large) * (1.0 - 0.25 * crack);
	vec3 rock_tex = rock_photo / max(dot(rock_photo, vec3(0.333)), 0.05) * dot(rock_plain, vec3(0.333));
	rock_tex = mix(rock_tex, rock_photo * (0.85 + 0.3 * n_large), 0.6);
	col = mix(col, rock_tex, lca.b);
	// quarry / landfill: pale churned gravel
	col = mix(col, quarry_color * (0.82 + 0.3 * n_fine) * (0.9 + 0.15 * n_mid), lca.a);
	// salt pans: white crust in polygons, pink brine in the hollows
	float cells = smoothstep(0.42, 0.58, texture(noise_detail, world_pos.xz / 3.5).r);
	col = mix(col, mix(salt_pink, salt_color, cells) * (0.95 + 0.05 * n_fine), lcb.r);
	// farmland: tilled rows, a little green in them
	float rows = sin(world_pos.x * 2.2 + world_pos.z * 0.4) * 0.5 + 0.5;
	vec3 farm = mix(farm_color * (0.85 + 0.25 * rows), patch_green * 0.9, smoothstep(0.6, 0.8, n_mid) * 0.5);
	col = mix(col, farm * (0.92 + 0.12 * n_fine), lcb.g);
	col = mix(col, wetland_color * (0.85 + 0.25 * n_mid), lcb.b);
	// shingle: grey pebbles
	float pebble = texture(noise_detail, world_pos.xz * 2.7).r;
	col = mix(col, shingle_color * (0.7 + 0.5 * pebble), lcb.a);
	float bare_cover = max(max(lca.r, lca.b), max(max(lca.a, lcb.r), lcb.a));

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
	patch_mask *= 1.0 - bare_cover;          // no grass on sand, rock, quarries or salt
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
