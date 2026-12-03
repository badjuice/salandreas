shader_type sky;
// HDRI skybox (equirectangular) with the part below the horizon blended into a sandy haze,
// so nothing dark shows past the edge of the map. The DirectionalLight "Sun" in main.tscn is
// aimed at the sun of this image (see README).

uniform sampler2D panorama : filter_linear, repeat_enable;
uniform float energy = 2.5;
uniform float max_value = 60.0;          // clamp the sun disc so glow doesn't explode
uniform vec3 ground_color : source_color = vec3(0.86, 0.80, 0.70);
uniform float ground_blend = 0.08;       // how far below the horizon the fade reaches

void sky() {
	vec3 d = normalize(EYEDIR);
	vec2 uv = vec2(atan(d.x, -d.z) / TAU + 0.5, acos(clamp(d.y, -1.0, 1.0)) / PI);
	vec3 col = min(textureLod(panorama, uv, 0.0).rgb * energy, vec3(max_value));
	// below the horizon: fade into a pale sandy haze (only seen past the edge of the map)
	float g = smoothstep(0.0, -ground_blend, d.y);
	COLOR = mix(col, ground_color, g);
}
