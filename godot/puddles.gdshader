shader_type spatial;
render_mode cull_disabled, shadows_disabled, specular_schlick_ggx;

varying flat float phase;

void vertex() {
	phase = float(INSTANCE_ID) * 1.73;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float rim = length(p) + 0.075 * sin(p.x * 17.0 + phase) + 0.045 * sin(p.y * 28.0 - p.x * 13.0);
	if (rim > 0.94) {
		discard;
	}
	float wet = 1.0 - smoothstep(0.61, 0.94, rim);
	float grazing = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.8);
	float wave = sin(p.x * 13.0 + p.y * 18.0 + TIME * 0.85 + phase) * sin(p.y * 20.0 - TIME * 0.62);
	vec3 sky_tint = vec3(0.175, 0.255, 0.325);
	float sliver = pow(max(0.0, 1.0 - abs(p.x + sin(phase) * 0.34 + wave * 0.045)), 5.0) * (0.32 + 0.68 * UV.y);
	ALBEDO = mix(vec3(0.115, 0.105, 0.090), vec3(0.036, 0.051, 0.060), wet);
	ROUGHNESS = mix(0.72, 0.19, wet);
	SPECULAR = 0.48;
	EMISSION = wet * (sky_tint * grazing * 0.24 + vec3(0.30, 0.18, 0.075) * sliver * grazing * 0.13);
}

