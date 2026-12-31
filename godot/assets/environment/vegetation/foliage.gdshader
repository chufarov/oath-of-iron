shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, diffuse_burley, specular_schlick_ggx;

// Shared masked botanical atlas. Rooted motion: flexible grass reacts close
// to ground, heavy twigs/canopy only at their extremities (actual local y).
uniform sampler2D botanical : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec2 wind_direction = vec2(0.82, 0.57);
uniform float wind_strength : hint_range(0.0, 1.0) = 0.30;
uniform float wind_speed = 1.0;
uniform float grass_mode = 0.0;
uniform float shrub_mode = 0.0;
uniform vec3 foliage_tint : source_color = vec3(0.65, 0.62, 0.53);

void vertex() {
    vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
    vec2 wd = normalize(wind_direction);
    float phase = dot(wp.xz, vec2(0.42, 0.71));
    float gust = sin(TIME * wind_speed * 0.95 + phase) * 0.65
        + sin(TIME * wind_speed * 2.67 + phase * 1.7) * 0.20;
    float high = clamp((VERTEX.y - 1.5) / 5.2, 0.0, 1.0);
    float bend = high * high * 0.12;
    if (shrub_mode > 0.5) {
        bend = pow(clamp(VERTEX.y / 1.1, 0.0, 1.0), 2.0) * 0.13;
    }
    if (grass_mode > 0.5) {
        bend = pow(clamp(VERTEX.y / 0.48, 0.0, 1.0), 1.65) * 0.16;
    }
    VERTEX.xz += wd * (gust + 0.18) * bend * wind_strength;
    VERTEX.xz += vec2(-wd.y, wd.x) * sin(TIME*wind_speed*1.72 + phase*0.91)
       * bend * 0.22 * wind_strength;
}
void fragment() {
    vec4 leaf = texture(botanical, UV);
    ALBEDO = leaf.rgb * foliage_tint * COLOR.rgb;
    ALPHA = leaf.a;
    ALPHA_SCISSOR_THRESHOLD = 0.37;
    ROUGHNESS = 0.79;
    SPECULAR = 0.24;
    // Very subtle light transmission is represented by diffuse back face,
    // rather than a costly translucent pass or glossy plastic leaves.
    if (!FRONT_FACING) {
        NORMAL = -NORMAL;
    }
}
