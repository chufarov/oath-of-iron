shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Linear ARM (ambient occlusion, roughness, metallic) and real source normal maps.
uniform sampler2D stone_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D stone_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D stone_arm : filter_linear_mipmap, repeat_enable;
uniform sampler2D soil_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D soil_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D soil_arm : filter_linear_mipmap, repeat_enable;
uniform sampler2D edge_color : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D edge_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D edge_arm : filter_linear_mipmap, repeat_enable;
uniform float weather_wetness : hint_range(0, 1) = 0.12;
uniform int quality_level = 1;

void fragment() {
	// Vertex weights are authored from foundations, paths and runoff basins,
	// not random texture tint. Weights remain continuous across chunks.
	float stone = clamp(COLOR.r, 0.0, 1.0);
	float edge = clamp(COLOR.g, 0.0, 1.0) * (1.0 - stone);
	float soil = 1.0 - stone - edge;
	vec3 albedo = vec3(0.0);
	vec3 norm = vec3(0.0);
	vec3 arm_sample = vec3(0.0);
	if (stone > 0.0001) {
		albedo += texture(stone_color, UV).rgb * stone;
		norm += texture(stone_normal, UV).rgb * stone;
		arm_sample += texture(stone_arm, UV).rgb * stone;
	}
	if (soil > 0.0001) {
		vec2 soil_uv = UV * 1.53846;
		albedo += texture(soil_color, soil_uv).rgb * soil;
		norm += texture(soil_normal, soil_uv).rgb * soil;
		arm_sample += texture(soil_arm, soil_uv).rgb * soil;
	}
	if (edge > 0.0001) {
		vec2 edge_uv = UV * 1.53846 + vec2(0.167, 0.319);
		albedo += texture(edge_color, edge_uv).rgb * edge;
		norm += texture(edge_normal, edge_uv).rgb * edge;
		arm_sample += texture(edge_arm, edge_uv).rgb * edge;
	}
	// Broad changes break up repetitions without stretching the paving UV.
	float macro = 0.94 + 0.04 * sin(UV.x * 2.81 + sin(UV.y * 1.57))
		+ 0.035 * cos(UV.y * 2.11 + UV.x * 1.92);
	float runoff = clamp(COLOR.b * 0.52 + weather_wetness * 0.65, 0.0, 0.9);
	ALBEDO = albedo * macro * mix(1.0, 0.68, runoff);
	ROUGHNESS = clamp(mix(arm_sample.g, 0.33, runoff * 0.8), 0.31, 0.98);
	AO = mix(1.0, arm_sample.r, 0.72);
	AO_LIGHT_AFFECT = 0.15;
	METALLIC = 0.0;
	SPECULAR = 0.33;
	NORMAL_MAP = norm;
	NORMAL_MAP_DEPTH = quality_level == 0 ? 0.58 : 0.86;
}
