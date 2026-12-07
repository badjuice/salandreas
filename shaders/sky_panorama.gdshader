shader_type sky;
// HDRI skybox (equirectangular) with the horizon and the part below it blended into a haze,
// so nothing dark shows past the edge of the map. The DirectionalLight "Sun" in main.tscn is
// aimed at the sun of this image (see README).

uniform sampler2D panorama : filter_linear, repeat_enable;
uniform float energy = 2.5;
uniform float max_value = 60.0;          // clamp the sun disc so glow doesn't explode
uniform vec3 ground_color : source_color = vec3(0.86, 0.80, 0.70);
uniform float ground_blend = 0.08;       // how far below the horizon the fade reaches
// Saharan dust haze (bruma seca): the whole sky is washed toward the dust colour, much more
// so near the horizon, with a bright glow around the sun. The dust colour is ground_color,
// which is also the fog colour in main.tscn, so far hills and the sea fade into the same
// colour as the sky behind them.
uniform float haze_height = 0.5;         // how high the thick part of the haze reaches
uniform float haze_curve = 1.8;          // how quickly it thins with height
uniform float haze_energy = 1.0;         // match the fog's fog_light_energy
uniform float dust = 0.45;               // wash over the whole sky, even overhead
uniform float sun_glow = 0.6;            // forward scattering around the sun
uniform float sun_dim = 0.4;             // how much the dust dims the sun disc

void sky() {
	vec3 d = normalize(EYEDIR);
	vec2 uv = vec2(atan(d.x, -d.z) / TAU + 0.5, acos(clamp(d.y, -1.0, 1.0)) / PI);
	vec3 col = min(textureLod(panorama, uv, 0.0).rgb * energy, vec3(max_value * (1.0 - sun_dim)));
	float s = max(dot(d, LIGHT0_DIRECTION), 0.0);
	vec3 haze = ground_color * haze_energy * (1.0 + sun_glow * (pow(s, 6.0) + 0.6 * pow(s, 40.0)));
	float up = pow(1.0 - clamp(d.y / haze_height, 0.0, 1.0), haze_curve);
	float g = max(max(dust, up), smoothstep(0.0, -ground_blend, d.y));
	COLOR = mix(col, haze, g);
}
