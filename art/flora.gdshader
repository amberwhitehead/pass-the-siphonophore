shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, fog_disabled;

uniform sampler2D sprite_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform float phase;
uniform float sway_amp = 0.032;
uniform float tint_dim = 1.0;
uniform vec2 prop_size = vec2(220.0, 220.0);
uniform vec4 swimmer_rel; // (dx, dy, speed_norm, glow) of nearest swimmer in world units

void fragment() {
	vec2 uv = UV;
	// Anchor sway near the base (UV.y = 1.0) so tips sway organically in the current.
	float flex = pow(clamp(1.0 - uv.y, 0.0, 1.0), 1.45);
	float t = TIME * 1.15 + phase;
	float wave = sin(t + uv.y * 2.8) * sway_amp + cos(t * 0.63 + uv.x * 2.1) * (sway_amp * 0.45);

	// Client-side gentle bend away from the nearest swimmer's wake + subtle bioluminescent shimmer.
	float dist = length(swimmer_rel.xy);
	float proximity = 1.0 - smoothstep(40.0, 260.0, dist);
	vec2 away = dist > 1.0 ? -swimmer_rel.xy / dist : vec2(0.0);
	float wake = proximity * (0.045 + 0.065 * swimmer_rel.z);

	uv.x += (wave + away.x * wake) * flex;
	uv.y += (away.y * wake * 0.5) * flex;

	if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
		discard;
	}
	vec4 tex = texture(sprite_tex, uv);
	float shimmer = 1.0 + proximity * (0.22 + 0.35 * swimmer_rel.w);
	ALBEDO = tex.rgb * tint_dim * shimmer;
	ALPHA = tex.a * (0.86 * tint_dim);
}
