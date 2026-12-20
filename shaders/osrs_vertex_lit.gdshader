shader_type spatial;
render_mode specular_disabled, ambient_light_disabled, cull_back, diffuse_lambert;

// Lightweight OSRS 16-bit HSL -> baked sRGB vertex-lit mobile shader.
// Properly normalized by 1/PI so stone cobbles, bark, and metals keep exact OSRS saturation
// while gentle half-Lambert sun wrap prevents pitch-black castle interiors.

uniform vec4 albedo_tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform bool use_albedo_texture = false;
uniform sampler2D texture_albedo : source_color, filter_nearest_mipmap, repeat_enable;
uniform float ambient_floor : hint_range(0.05, 0.50) = 0.24;
uniform vec3 sky_ambient_color : source_color = vec3(0.82, 0.86, 0.94);

void fragment() {
	vec3 base_rgb = COLOR.rgb * albedo_tint.rgb;
	float base_alpha = COLOR.a * albedo_tint.a;
	if (use_albedo_texture) {
		vec4 tex = texture(texture_albedo, UV);
		base_rgb *= tex.rgb;
		base_alpha *= tex.a;
	}
	ALBEDO = base_rgb;
	ALPHA = base_alpha;
	METALLIC = 0.0;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	// Gentle sky ambient fill so unlit indoor castle walls stay legible without washing out colors
	EMISSION = base_rgb * sky_ambient_color * (ambient_floor * 0.65);
}

void light() {
	float half_lambert = dot(NORMAL, LIGHT) * 0.5 + 0.5;
	float wrapped = mix(0.28, 1.0, half_lambert * half_lambert);
	// Divide by PI to match Godot 4 physical Lambert irradiance convention
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * (wrapped * 0.78 / PI) * PI * 0.42;
}
