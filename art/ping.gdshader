shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled;

uniform sampler2D tissue : filter_linear_mipmap, repeat_enable;
uniform vec3 color : source_color = vec3(0.4, 0.95, 0.9);
uniform float progress = 0.0; // 0..1 expanding caustic wave
uniform float intensity = 1.0;
uniform float mode = 0.0;     // 0=expanding ping ripple, 1=soft ambient bioluminescent cloud

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float r = length(p);
	if (r > 1.0) {
		discard;
	}
	float t = TIME * 0.65;
	float a = atan(p.y, p.x);
	vec3 n1 = texture(tissue, p * 0.45 + vec2(t * 0.08, -t * 0.06)).rgb;
	vec3 n2 = texture(tissue, p * 1.15 - n1.rg * 0.14 + vec2(-t * 0.05, t * 0.09)).rgb;

	float edge_fade = 1.0 - smoothstep(0.72, 1.0, r);
	vec3 col = vec3(0.0);

	if (mode < 0.5) {
		// Organic caustic wave crest (warped by tissue fibers — zero hard geometric circles!)
		float target_r = 0.12 + 0.82 * sqrt(clamp(progress, 0.0, 1.0));
		float warp = 0.065 * (n1.r - 0.5) + 0.032 * (n2.g - 0.5) + 0.022 * sin(a * 5.0 - t * 3.0);
		float crest = exp(-pow((r - (target_r + warp)) / (0.055 + 0.045 * progress), 2.0));
		float echo = exp(-pow((r - (target_r * 0.66 - warp * 0.7)) / 0.07, 2.0)) * 0.42;
		float filaments = 0.45 + 0.85 * n2.g + 0.35 * pow(n1.b, 2.0);
		float fade = pow(1.0 - clamp(progress, 0.0, 1.0), 1.65);
		col = color * (crest + echo) * filaments * fade * intensity * edge_fade;
	} else {
		// Soft organic bioluminescent aura / shimmer cloud (for Flares, Siphons, Vents)
		float warp = 0.12 * (n1.r - 0.5) + 0.06 * (n2.g - 0.5);
		float glow = exp(-pow((r + warp) * 1.75, 2.0)) * (0.55 + 0.65 * n1.r + 0.35 * n2.g);
		float motes = pow(n2.b, 3.0) * (1.0 - r) * 0.75;
		col = color * (glow + motes) * intensity * edge_fade;
	}

	ALBEDO = col;
	ALPHA = clamp(max(col.r, max(col.g, col.b)), 0.0, 1.0);
}
