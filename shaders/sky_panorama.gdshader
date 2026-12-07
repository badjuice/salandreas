shader_type sky;
// HDRI skybox (equirectangular) with the horizon and the part below it blended into a haze,
// so nothing dark shows past the edge of the map. The DirectionalLight "Sun" in main.tscn is
// aimed at the sun of this image (see README).

uniform sampler2D panorama : filter_linear, repeat_enable;
uniform float energy = 2.5;
uniform float max_value = 60.0;          // clamp the sun disc so glow doesn't explode
uniform vec3 ground_color : source_color = vec3(0.86, 0.80, 0.70);
uniform float ground_blend = 0.08;       // how far below the horizon the fade reaches
// a haze band just above the horizon in the ground colour, which is also the fog colour
// (main.tscn): far hills and the sea fade into the same colour as the sky behind them
uniform float haze_height = 0.08;
uniform float haze_energy = 1.0;          // match the fog's fog_light_energy

void sky() {
	vec3 d = normalize(EYEDIR);
	vec2 uv = vec2(atan(d.x, -d.z) / TAU + 0.5, acos(clamp(d.y, -1.0, 1.0)) / PI);
	vec3 col = min(textureLod(panorama, uv, 0.0).rgb * energy, vec3(max_value));
	// near and below the horizon: fade into the haze (the fog colour)
	float g = max(smoothstep(0.0, -ground_blend, d.y), 1.0 - smoothstep(0.0, haze_height, d.y));
	COLOR = mix(col, ground_color * haze_energy, g);
}
