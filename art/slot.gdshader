shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, fog_disabled;
#include "res://art/optics.gdshaderinc"

uniform vec4 capsules[4];
uniform int capsule_count;
uniform float capsule_radius;
uniform vec2 box_size;
uniform float hold_ratio;
uniform float locked;
uniform float is_grand;

float sdCapsule(vec2 p, vec2 a, vec2 b, float r) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-5), 0.0, 1.0);
	return length(pa - ba * h) - r;
}

float smin(float a, float b, float k) {
	float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
	return mix(b, a, h) - k * h * (1.0 - h);
}

void fragment() {
	vec2 world_rel = (UV - 0.5) * box_size;
	vec2 local = rotation(-angle) * world_rel;

	float t = TIME * 0.38;
	vec2 st = local * 0.0046 + seed * 0.13;
	vec3 tex = texture(tissue, st).rgb;
	vec3 fine = texture(tissue, st * 2.6 + tex.rg * 0.03).rgb;

	float sdf = 10000.0;
	for (int i = 0; i < 4; i++) {
		if (i >= capsule_count) break;
		vec4 c = capsules[i];
		float d = sdCapsule(local, c.xy, c.zw, capsule_radius + 7.0);
		sdf = smin(sdf, d, 16.0);
	}

	float warp = 3.2 * (tex.r - 0.5) + 1.4 * (fine.r - 0.5);
	float d_recess = sdf + warp;
	float plinth_w = 48.0 + 18.0 * is_grand;
	float d_plinth = d_recess - plinth_w;

	float aa = max(1.6, viewport_span.x / max(VIEWPORT_SIZE.x, 1.0) * 1.5);
	float in_plinth = 1.0 - smoothstep(-aa, aa, d_plinth);
	float in_recess = 1.0 - smoothstep(-aa, aa, d_recess);

	// Carved stone plinth exterior + recessed dark socket interior.
	float stone_h = (1.0 - in_recess) * (0.55 + 0.30 * tex.r + 0.15 * fine.r) - in_recess * 0.45;
	vec2 grad = vec2(-dFdx(stone_h), -dFdy(stone_h)) * 28.0;
	vec3 n = normalize(vec3(grad, 1.0));
	float facing = max(0.0, dot(KEY, n));

	vec3 stone_col = mix(vec3(0.035, 0.095, 0.145), vec3(0.11, 0.22, 0.29), facing * 0.7 + tex.r * 0.3);
	vec3 recess_col = vec3(0.006, 0.022, 0.042) * (0.7 + 0.5 * fine.r);

	// Glowing carved inner rim & runes (teal for sub-slots, warm gold-teal for Grand Socket).
	float rim_band = exp(-pow(d_recess / 9.5, 2.0));
	float pulse = 0.72 + 0.28 * sin(t * (4.5 * locked + 2.2));
	vec3 slot_glow = mix(vec3(0.24, 0.90, 0.84), vec3(1.0, 0.82, 0.36), clamp(is_grand * 0.45 + hold_ratio * 0.8 + locked, 0.0, 1.0));

	vec3 col = mix(stone_col, recess_col, in_recess);
	col += slot_glow * rim_band * (0.42 + 0.45 * tex.g + 0.85 * hold_ratio + 0.75 * locked) * pulse;
	col += slot_glow * in_recess * (0.08 + 0.28 * hold_ratio + 0.35 * locked) * (0.6 + 0.4 * tex.g);

	float outer_fade = 1.0 - smoothstep(-24.0, 4.0, d_plinth);
	ALBEDO = shoulder(col);
	ALPHA = in_plinth * outer_fade * 0.94;
}
