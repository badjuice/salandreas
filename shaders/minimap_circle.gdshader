shader_type canvas_item;

// Round minimap: clips the viewport texture to a circle and draws a border ring.

uniform float border_width = 0.075;    // of the radius; Minimap.BORDER must match
uniform vec4 border_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);

void fragment() {
	float r = length(UV - vec2(0.5)) * 2.0;
	float aa = fwidth(r) * 1.5;
	vec4 map = texture(TEXTURE, UV);
	float inner = 1.0 - smoothstep(1.0 - border_width - aa, 1.0 - border_width, r);
	float outer = 1.0 - smoothstep(1.0 - aa, 1.0, r);
	COLOR = mix(border_color, map, inner);
	COLOR.a *= outer;
}
