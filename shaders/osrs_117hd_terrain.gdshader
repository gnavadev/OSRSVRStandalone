shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, cull_back;

// 117HD-Inspired Procedural Ground Micro-Detail Shader for OSRS Blended Terrain.
// Preserves Jagex's exact 5-tile blended underlay HSL colors while overlaying
// multi-octave world-space micro-grain and normal detail so grass, dirt paths,
// and stone courtyards look crisp up close in VR and 1080p desktop view.

uniform float micro_detail_strength : hint_range(0.0, 0.35) = 0.14;
uniform float macro_variation_strength : hint_range(0.0, 0.25) = 0.07;

varying vec3 v_world_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	v += 0.55 * value_noise(p);
	v += 0.30 * value_noise(p * 2.35 + vec2(17.1, 9.4));
	v += 0.15 * value_noise(p * 5.70 + vec2(3.7, 28.2));
	return v;
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 wp = v_world_pos.xz;
	float micro = fbm(wp * 7.5) - 0.5;
	float macro = value_noise(wp * 0.85) - 0.5;
	float detail = 1.0 + micro * micro_detail_strength + macro * macro_variation_strength;

	ALBEDO = clamp(COLOR.rgb * detail, vec3(0.0), vec3(1.0));
	ROUGHNESS = clamp(0.88 - micro * 0.10, 0.72, 0.98);
	METALLIC = 0.0;
	SPECULAR = 0.16;
}
