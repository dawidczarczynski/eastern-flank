// Sky of the graphics study (TASK-317a, tools/look_study.gd): a horizon-to-zenith gradient with a
// procedural cloud deck, a clear gap above the horizon and a soft glow round the sun. Used by the
// study looks only, in place of the battle's panorama; it also gives the ambient light its colour.
shader_type sky;

uniform vec3 zenith : source_color = vec3(0.35, 0.5, 0.68);
uniform vec3 horizon : source_color = vec3(0.75, 0.82, 0.88);
uniform vec3 below : source_color = vec3(0.3, 0.3, 0.28);
uniform vec3 cloud_dark : source_color = vec3(0.3, 0.36, 0.4);
uniform vec3 cloud_light : source_color = vec3(0.9, 0.9, 0.9);
// Share of the sky under clouds, size of the clouds, and the elevations (sine) the clear gap at the
// horizon ends between.
uniform float cover : hint_range(0.0, 1.0) = 0.4;
uniform float cloud_size = 1.0;
uniform vec2 gap = vec2(0.02, 0.12);
uniform float glow = 0.3;

float hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p) {
	float sum = 0.0;
	float amplitude = 0.5;
	for (int i = 0; i < 5; i++) {
		sum += noise(p) * amplitude;
		p = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * p * 2.03;
		amplitude *= 0.5;
	}
	return sum;
}

void sky() {
	float up = max(EYEDIR.y, 0.0);
	vec3 colour = mix(horizon, zenith, pow(up, 0.6));
	if (EYEDIR.y > 0.0) {
		vec2 p = EYEDIR.xz / (EYEDIR.y + 0.15) / cloud_size;
		float shape = fbm(p + vec2(3.7, 1.9));
		float mask = smoothstep(0.72 - 0.5 * cover, 0.9 - 0.5 * cover, shape + 0.12);
		float lit = fbm(p * 1.7 + 8.0);
		vec3 cloud = mix(cloud_dark, cloud_light, smoothstep(0.45, 0.75, lit) * (1.0 - 0.6 * mask * cover));
		colour = mix(colour, cloud, mask * smoothstep(gap.x, gap.y, up));
	} else {
		colour = mix(horizon, below, smoothstep(0.0, 0.25, -EYEDIR.y));
	}
	if (LIGHT0_ENABLED) {
		colour += LIGHT0_COLOR * glow * pow(max(dot(EYEDIR, LIGHT0_DIRECTION), 0.0), 12.0);
	}
	COLOR = colour;
}
