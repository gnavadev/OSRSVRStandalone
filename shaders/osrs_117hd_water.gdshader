shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, cull_disabled;

// 117HD-Inspired River Lum & Fountain Water Shader.
// Blends OSRS water texture with dual scrolling ripple normals, deep sapphire-teal
// 117HD water tint, sky Fresnel sheen, and warm sunlight specular highlights.

uniform sampler2D water_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform bool has_water_tex = true;
uniform vec3 deep_water_tint : source_color = vec3(0.11, 0.31, 0.46);
uniform vec3 shallow_highlight : source_color = vec3(0.24, 0.52, 0.68);
uniform float wave_speed : hint_range(0.05, 1.5) = 0.32;

varying vec3 v_world_pos;

float h21(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(h21(i), h21(i + vec2(1.0, 0.0)), f.x),
		mix(h21(i + vec2(0.0, 1.0)), h21(i + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 wp = v_world_pos.xz;
	float t = TIME * wave_speed;
	vec2 uv1 = wp * 0.55 + vec2(t * 0.45, -t * 0.32);
	vec2 uv2 = wp * 1.15 + vec2(-t * 0.38, t * 0.51);

	float w1 = vnoise(uv1 * 3.2);
	float w2 = vnoise(uv2 * 4.6);
	float ripple = (w1 * 0.6 + w2 * 0.4);

	vec3 base_col = mix(deep_water_tint, shallow_highlight, ripple * 0.65);
	if (has_water_tex) {
		vec3 tex_c = texture(water_tex, UV + vec2(t * 0.08, -t * 0.06)).rgb;
		base_col = mix(base_col, tex_c * vec3(0.58, 0.85, 1.05), 0.42);
	}

	// Perturb normal slightly for crisp 117HD sun sparkles
	float dx = (vnoise((wp + vec2(0.06, 0.0)) * 3.8 + t) - ripple) * 0.38;
	float dz = (vnoise((wp + vec2(0.0, 0.06)) * 3.8 - t) - ripple) * 0.38;
	NORMAL = normalize(NORMAL + vec3(dx, 0.0, dz));

	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	ALBEDO = mix(base_col, vec3(0.58, 0.76, 0.92), fresnel * 0.42);
	ROUGHNESS = 0.11;
	METALLIC = 0.04;
	SPECULAR = 0.72;
}
