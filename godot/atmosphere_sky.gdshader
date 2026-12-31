// Physically-inspired single scattering (Rayleigh phase + forward Mie lobe).
// No TIME, screen textures, or per-pixel asset fetches: radiance updates are throttled by LightingDirector.
// Cloud coverage is an analytic sky-plane approximation rather than volumetric cloud simulation.
shader_type sky;

uniform vec3 sun_direction = vec3(0.25, 0.7, 0.66);
uniform vec3 moon_direction = vec3(-0.25, -0.7, -0.66);
uniform vec3 sun_tint : source_color = vec3(1.0, 0.91, 0.78);
uniform float daylight : hint_range(0.0,1.0) = 1.0;
uniform float overcast : hint_range(0.0,1.0) = 0.2;
uniform float twilight : hint_range(0.0,1.0) = 0.0;
uniform float cloud_detail : hint_range(0.0,1.0) = 1.0;

float hash2(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}
float noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f*f*(3.0-2.0*f);
	return mix(mix(hash2(i), hash2(i+vec2(1.0,0.0)), u.x),
	           mix(hash2(i+vec2(0.0,1.0)), hash2(i+vec2(1.0,1.0)), u.x), u.y);
}
void sky() {
	vec3 d = normalize(EYEDIR);
	float h = clamp(d.y, 0.0, 1.0);
	float low = exp(-h * 4.5);
	float mu = dot(d, normalize(sun_direction));
	// Rayleigh wavelength response and phase; longer paths give a lighter, warmer horizon.
	float rayleigh_phase = 0.75 * (1.0 + mu*mu);
	vec3 zenith = vec3(0.16, 0.29, 0.49) * (0.8 + 0.2 * rayleigh_phase);
	vec3 horizon = vec3(0.54, 0.62, 0.72);
	vec3 blue = mix(zenith, horizon, low);
	float sun_facing = pow(max(0.0, mu), 4.0);
	vec3 evening = vec3(0.75, 0.34, 0.15) * (0.28 + 0.72 * sun_facing);
	blue = mix(blue, evening, twilight * low * 0.7);
	// Henyey-Greenstein Mie phase, limited to a soft forward lobe.
	float g = 0.80;
	float mie = (1.0-g*g) / max(pow(1.0+g*g-2.0*g*mu, 1.5), 0.01);
	float halo = min(0.38, mie*0.018) * (1.0 - overcast*0.68);
	blue += sun_tint * halo * (1.0 + twilight*0.55);
	vec3 night = mix(vec3(0.012,0.021,0.048), vec3(0.042,0.052,0.086), low);
	vec3 col = mix(night, blue, daylight);
	// Soft cloud cover projected on sky plane. Shader avoids texture streaming at runtime.
	vec2 p = d.xz / max(0.35, h+0.38) * 5.2;
	float f = noise2(p)*0.63 + noise2(p*2.08+4.3)*0.26;
	if (cloud_detail > 0.2) {
		f += noise2(p*4.4-1.6)*0.085;
	}
	if (cloud_detail > 0.75) {
		f += noise2(p*8.2+6.0)*0.025;
	}
	float cover = smoothstep(0.70-overcast*0.36, 0.86-overcast*0.44, f);
	cover *= smoothstep(0.01,0.22,h);
	vec3 cloud = mix(vec3(0.047,0.052,0.076), vec3(0.54,0.57,0.61), daylight);
	cloud *= mix(0.77,1.12,f);
	cloud = mix(cloud,vec3(0.93,0.50,0.26),twilight*daylight*sun_facing*0.22);
	col = mix(col, cloud, cover*(0.50+overcast*0.50));
	col = mix(col, cloud, overcast*0.20*daylight);
	// Sun and moon discs are small and hidden below horizon; cloud cover attenuates them.
	float sun_disk = smoothstep(0.99990,0.99996,mu) * step(0.0,sun_direction.y);
	col += sun_tint * sun_disk * 3.2 * (1.0-overcast) * (1.0-cover*0.90);
	float m = dot(d,normalize(moon_direction));
	float moon_disk = smoothstep(0.99985,0.99994,m) * step(0.0,moon_direction.y);
	col += vec3(0.53,0.61,0.78) * moon_disk * (1.0-daylight) * (1.0-overcast) * (1.0-cover);
	// Restrained stars in clear night sky, never included at daylight.
	vec2 star_uv = SKY_COORDS * vec2(420.0,210.0);
	vec2 sc = floor(star_uv);
	float star = step(0.996,hash2(sc))*(1.0-smoothstep(0.02,0.18,length(fract(star_uv)-0.5)));
	col += vec3(0.55,0.63,0.80) * star * (1.0-daylight)*(1.0-daylight) * (1.0-overcast) * smoothstep(0.03,0.26,h) * (1.0-cover);
	if (d.y < 0.0) {
		vec3 ground = mix(vec3(0.018,0.023,0.040),vec3(0.29,0.28,0.26),daylight);
		col = mix(col, ground, smoothstep(0.0,0.25,-d.y));
	}
	COLOR = max(col, vec3(0.0));
}
