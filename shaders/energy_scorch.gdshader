shader_type spatial;
render_mode unshaded, depth_draw_never, shadows_disabled;

uniform float scorch_opacity = 1.0;

void fragment() {
	vec2 offset = UV - vec2(0.5);
	float radius = length(offset);
	float angle = atan(offset.y, offset.x);
	float char_edge = 0.28 + 0.05 * sin(angle * 7.0) + 0.025 * cos(angle * 13.0);
	float charred = 1.0 - smoothstep(char_edge - 0.06, char_edge + 0.07, radius);
	float ember = smoothstep(char_edge - 0.10, char_edge, radius) * charred;
	ALBEDO = mix(vec3(0.06, 0.027, 0.016), vec3(0.80, 0.26, 0.05), ember * scorch_opacity);
	ALPHA = charred * scorch_opacity * 0.92;
}
