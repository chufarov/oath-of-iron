shader_type spatial;
render_mode shadows_disabled, specular_schlick_ggx;

uniform float weather_wetness = 0.12;
varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	float edge = 1.0 - smoothstep(0.58, 1.0, length(UV * 2.0 - 1.0));
	float wave_a = sin(world_pos.x * 18.0 + world_pos.z * 11.0 + TIME * 0.72);
	float wave_b = cos(world_pos.x * 13.0 - world_pos.z * 17.0 + TIME * 0.59);
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	NORMAL_MAP = vec3(0.5 + 0.007 * wave_a, 0.5 + 0.006 * wave_b, 1.0);
	NORMAL_MAP_DEPTH = 0.65;
	// Shallow earth-tinted rainwater, reflected sky through PBR (not emissive).
	ALBEDO = mix(vec3(0.115, 0.091, 0.064), vec3(0.17, 0.20, 0.19), fresnel * 0.66);
	ROUGHNESS = 0.22 + 0.13 * (1.0 - edge);
	SPECULAR = 0.64;
	METALLIC = 0.0;
	ALPHA = clamp(edge * (0.46 + weather_wetness * 0.36 + fresnel * 0.20), 0.0, 0.86);
}
