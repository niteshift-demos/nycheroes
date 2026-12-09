shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 beam_tint : source_color = vec4(1.0, 0.52, 0.12, 1.0);
uniform float beam_strength = 1.0;

void fragment() {
	float pulse = 0.90 + 0.10 * sin(UV.y * 55.0 - TIME * 24.0);
	ALBEDO = beam_tint.rgb;
	ALPHA = beam_strength * pulse;
}
