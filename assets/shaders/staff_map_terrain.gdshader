// The living land of the staff map (TASK-349, ADR 0058): the real woods, towns, marshes, waters
// and relief of the map's graphic layers (ADR 0018) seen from the air in the evening. The west is
// still lit by the low sun, the east lies in dusk. Outlines are real (250 m raster, bent into
// natural edges); field strips, crowns, streets and houses inside them are made up here. Woods and
// houses stand up through a short ray march over the relief mesh. The hex terrain is never read.
// Works in sRGB and shows the result as is (unshaded, no conversion).
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled;

// r woods, g towns, b marsh, a water, with mipmaps (StaffMapTerrain.build_mask): a coarse level is
// a cheap blurred density.
uniform sampler2D mask_tex : filter_linear_mipmap, repeat_disable;
uniform sampler2D water_tex : filter_linear, repeat_disable;
uniform sampler2D relief_tex : filter_linear, repeat_disable;
// Random bytes, one per texel (StaffMapTerrain.build_noise): value noise costs one read.
uniform sampler2D noise_tex : filter_linear, repeat_enable;
// World rectangles (x, z origin; width, depth) of the water / cover and of the relief pixels.
uniform vec4 layer_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec4 relief_rect = vec4(0.0, 0.0, 1.0, 1.0);
uniform float relief_flat = 0.70588;
// Countries (TASK-114): coverage, one channel each; those closed to the viewer lie a little
// darker. With the political tint on (P) each country also takes its tint, the closed ones a
// hatch.
uniform sampler2D country_tex : filter_linear, repeat_disable;
uniform vec4 country_tint[4];
uniform vec4 country_closed = vec4(0.0);
uniform float politics_on = 0.0;

const int STEPS = 12;
const float TALL = 0.12;  // tallest woods and houses, hex units
const float BLOCK = 0.15;  // street spacing, hex units
const float NOISE_SIZE = 256.0;
const vec2 SUN = vec2(-0.943858, -0.330350);  // low in the west
const vec3 SUN_3D = vec3(-0.827, 0.4819, -0.2894);
const vec3 LAMP = vec3(1.0, 0.70, 0.38);

varying vec2 ground;

void vertex() {
	ground = VERTEX.xz;
}

float hash(vec2 v) {
	v = fract(v * vec2(123.34, 456.21));
	v += dot(v, v + 45.32);
	return fract(v.x * v.y);
}

float value_noise(vec2 v) {
	vec2 i = floor(v);
	vec2 f = fract(v);
	f = f * f * (3.0 - 2.0 * f);
	return textureLod(noise_tex, (i + f + 0.5) / NOISE_SIZE, 0.0).r;
}

float layered_noise(vec2 v, int octaves) {
	float share = 0.5;
	float total = 0.0;
	for (int i = 0; i < octaves; i++) {
		total += share * value_noise(v);
		v = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * v * 2.03 + 17.3;
		share *= 0.5;
	}
	return total;
}

// Distance to the nearest jittered point (x), its random number (y) and the way from it (zw).
vec4 cells(vec2 v) {
	vec2 i = floor(v);
	float best = 9.0;
	vec2 id = i;
	vec2 way = vec2(0.0);
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 c = i + vec2(float(x), float(y));
			vec2 q = v - c - 0.15 - 0.7 * vec2(hash(c), hash(c + 7.7));
			float d = dot(q, q);
			if (d < best) {
				best = d;
				id = c;
				way = q;
			}
		}
	}
	return vec4(sqrt(best), hash(id + 1.3), way);
}

vec4 mask(vec2 g, float lod) {
	return textureLod(mask_tex, (g - layer_rect.xy) / layer_rect.zw, lod);
}

// Bends the 250 m raster into natural outlines.
vec2 bend(vec2 g) {
	vec2 slow = vec2(value_noise(g * 7.0), value_noise(g * 7.0 + 31.7)) - 0.5;
	vec2 fast = vec2(value_noise(g * 23.0), value_noise(g * 23.0 + 9.1)) - 0.5;
	return g + slow * 0.13 + fast * 0.05;
}

vec2 turned(vec2 g, float angle) {
	float c = cos(angle);
	float s = sin(angle);
	return vec2(c * g.x - s * g.y, s * g.x + c * g.y);
}

// Street plan of a quarter turned by `angle`: x = on a street, y = house height 0..1, z = lot.
vec3 streets(vec2 g, float angle, float centre) {
	vec2 q = turned(g, angle) / BLOCK;
	vec2 block = floor(q);
	vec2 f = fract(q);
	float gap = min(min(f.x, 1.0 - f.x), min(f.y, 1.0 - f.y));
	float street = 1.0 - smoothstep(0.06, 0.10, gap);
	vec2 lot = floor(f * 3.0);
	vec2 l = fract(f * 3.0);
	float r = hash(block * 5.0 + lot + 2.2);
	float walls = step(0.12, min(min(l.x, 1.0 - l.x), min(l.y, 1.0 - l.y)));
	float built = step(mix(0.45, 0.10, centre), r) * walls * (1.0 - street);
	return vec3(street, built * mix(0.16 + 0.18 * r, 0.30 + 0.70 * r * r, centre), r);
}

// Long strips, turned from village to village; `far` fades them into their mean colour.
vec3 fields(vec2 g, float big, float mid, float upx) {
	vec3 mean = vec3(0.305, 0.315, 0.195);
	vec3 colour = mean;
	float keep = 0.75 - 0.65 * smoothstep(0.02, 0.07, upx);
	vec4 village = cells(g * 0.75 + (mid - 0.5) * 0.5);
	vec2 strip = turned(g, village.y * 3.1) * vec2(3.2, 9.5);
	strip.x += hash(vec2(floor(strip.y), village.y * 91.0));
	float r = hash(floor(strip) + floor(village.y * 57.0));
	vec3 crop = mix(vec3(0.27, 0.315, 0.185), vec3(0.37, 0.335, 0.21), smoothstep(0.3, 0.9, r));
	crop = mix(crop, vec3(0.235, 0.30, 0.175), step(r, 0.25));
	float side = fract(strip.y);
	float hedge = 1.0 - smoothstep(0.0, 0.07, min(side, 1.0 - side));
	crop *= 1.0 - 0.16 * hedge * (1.0 - smoothstep(0.008, 0.02, upx));
	colour = mix(mean, crop, keep);
	return colour * (0.80 + 0.45 * big) * (0.92 + 0.16 * mid);
}

// Crowns with their own light, conifers and broadleaves; `toward` = woods on the sunny side.
vec3 woods(vec2 g, float mid, float toward, float upx) {
	float kind = smoothstep(0.42, 0.62, layered_noise(g * 1.3 + 40.0, 4));
	vec3 crown = mix(vec3(0.075, 0.135, 0.115), vec3(0.155, 0.185, 0.095), kind);
	float stand = layered_noise(g * 6.0, 4) - layered_noise((g + SUN * 0.06) * 6.0, 4);
	float light = 0.86 + 1.4 * stand;
	float near = 1.0 - smoothstep(0.010, 0.024, upx);
	if (near > 0.0) {
		vec4 tree = cells(g * 26.0);
		vec3 n = normalize(vec3(tree.z * 1.5, 0.55, tree.w * 1.5));
		float lit = 0.42 + 0.95 * max(dot(n, SUN_3D), 0.0);
		lit *= 1.0 - 0.35 * smoothstep(0.35, 0.65, tree.x);
		light = mix(light, lit * (0.82 + 0.36 * tree.y) + 0.8 * stand, near);
	}
	vec3 colour = crown * light * (0.85 + 0.45 * mid);
	colour += vec3(0.16, 0.10, 0.03) * max(light - 0.95, 0.0);
	return colour + vec3(0.13, 0.085, 0.03) * (1.0 - smoothstep(0.1, 0.6, toward));
}

vec3 town_ground(vec3 plan, float centre, float near) {
	vec3 house = mix(vec3(0.33, 0.215, 0.165), vec3(0.27, 0.26, 0.245), step(0.35, plan.z));
	house = mix(house, vec3(0.33, 0.33, 0.34) * (0.75 + 0.5 * plan.z), centre);
	vec3 yard = mix(vec3(0.19, 0.225, 0.13), vec3(0.20, 0.20, 0.19), centre);
	vec3 colour = mix(yard, house, step(0.01, plan.y));
	colour = mix(colour, vec3(0.155, 0.15, 0.15), plan.x);
	vec3 far = mix(vec3(0.235, 0.215, 0.175), vec3(0.25, 0.245, 0.24), centre);
	return mix(far, colour, near);
}

// Street lamps and some windows; from afar a warm grain.
float town_lights(vec2 g, vec3 plan, float angle, float centre, float wall, float near) {
	vec2 q = turned(g, angle) / BLOCK;
	vec2 f = fract(q);
	vec2 off = min(f, 1.0 - f);
	vec2 along = 1.0 - smoothstep(vec2(0.10), vec2(0.40), abs(fract(q * 4.0) - 0.5));
	vec2 on = 1.0 - smoothstep(vec2(0.02), vec2(0.11), off);
	float dots = max(on.x * along.y, on.y * along.x);
	float window = step(0.01, plan.y) * step(0.72, hash(floor(q * 9.0) + 4.4));
	float close = dots * 1.5 + plan.x * 0.62 + window * 0.75 * (0.35 + 0.65 * wall) + 0.10;
	float grain = 0.36 + 0.75 * smoothstep(0.45, 0.85, value_noise(g * 17.0)) + 0.50 * centre;
	float busy = mix(0.45, 1.0, centre) * (0.55 + 0.9 * value_noise(g * 5.0));
	return busy * mix(grain, close, near);
}

// Depth, the mirrored sky, ripples.
vec3 water_colour(vec2 g, vec3 sky, float toward, float dusk, float steep, float upx) {
	float deep = smoothstep(0.42, 0.98, mask(g, 2.2).a);
	vec3 body = mix(vec3(0.075, 0.215, 0.255), vec3(0.018, 0.098, 0.165), deep);
	vec2 at = g + vec2(TIME * 0.006, TIME * 0.003);
	float swell = layered_noise(at * vec2(1.6, 3.4) + 7.0, 4);
	float mirror = clamp(0.16 + 0.75 * pow(1.0 - steep, 1.6), 0.0, 0.7) * (0.65 + 0.7 * swell);
	vec3 colour = mix(body, sky, mirror * 0.62);
	float near = 1.0 - smoothstep(0.006, 0.03, upx);
	if (near > 0.0) {
		float ripple = value_noise(at * vec2(22.0, 60.0)) * 0.6
			+ value_noise(at * vec2(60.0, 150.0)) * 0.4;
		colour += sky * (ripple - 0.5) * 0.16 * near;
		float glint = smoothstep(0.80, 0.92, ripple) * (1.0 - smoothstep(0.004, 0.014, upx));
		colour += vec3(1.0, 0.80, 0.55) * glint * 0.22 * (1.0 - 0.6 * dusk);
	}
	return colour * (1.0 - 0.45 * smoothstep(0.3, 0.7, toward) * (1.0 - deep));
}

// Water share at g: four bilinear taps half a pixel apart (StaffMapTerrain.water_at).
float water_share(vec2 g) {
	vec2 uv = (g - layer_rect.xy) / layer_rect.zw;
	vec2 o = vec2(0.5) / vec2(textureSize(water_tex, 0));
	return 0.25 * (
		textureLod(water_tex, uv - o, 0.0).r + textureLod(water_tex, uv + o, 0.0).r
		+ textureLod(water_tex, uv + vec2(-o.x, o.y), 0.0).r
		+ textureLod(water_tex, uv + vec2(o.x, -o.y), 0.0).r
	);
}

void fragment() {
	// Hex units per screen pixel: every fine detail fades out before it flickers.
	float upx = max(length(dFdx(ground)), length(dFdy(ground)) * 0.6);
	float texels = float(textureSize(mask_tex, 0).x) / layer_rect.z;
	float lod = max(0.6, log2(max(upx * texels, 0.001)));
	vec3 eye = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	vec2 lean = eye.xz / max(eye.y, 0.25);

	// Woods and houses stand up, only where there are any and only close enough to see it.
	vec4 around = mask(ground, 2.0);
	float centre = smoothstep(0.35, 0.85, mask(ground, 3.4).g);
	float angle = hash(floor(ground * 0.9 + (value_noise(ground * 1.7) - 0.5))) * 1.5;
	float detail = 1.0 - smoothstep(0.022, 0.055, upx);
	vec2 g = ground;
	float top = 0.0;
	float wall = 0.0;
	if (detail > 0.01 && around.r + around.g > 0.01) {
		for (int i = 0; i <= STEPS; i++) {
			float h = TALL * (1.0 - float(i) / float(STEPS));
			vec2 at = ground + lean * h;
			vec4 m = mask(bend(at), lod);
			float tall = 0.0;
			if (m.r > 0.44) {
				tall = 0.42 + 0.30 * value_noise(at * 11.0) + 0.22 * value_noise(at * 38.0);
				tall *= smoothstep(0.44, 0.60, m.r);
			}
			if (m.g > 0.45) {
				tall = max(tall, streets(at, angle, centre).y);
			}
			tall *= TALL * detail;
			if (tall >= h) {
				g = at;
				top = h / TALL;
				wall = smoothstep(0.004, 0.014, tall - h);
				break;
			}
		}
	}

	vec2 uv = (g - layer_rect.xy) / layer_rect.zw;
	vec2 bent = bend(g);
	vec4 m = mask(bent, lod);
	float soft = clamp(0.05 + upx * 1.2, 0.05, 0.3);
	float water = mix(water_share(g + (bent - g) * 0.45), m.a, smoothstep(0.03, 0.10, upx));
	float water_edge = max(fwidth(water), 0.02);
	float wet = smoothstep(0.5 - water_edge, 0.5 + water_edge, water);
	float forest = smoothstep(0.5 - soft, 0.5 + soft, m.r) * (1.0 - wet);
	float urban = smoothstep(0.5 - soft, 0.5 + soft, m.g) * (1.0 - wet);
	float big = layered_noise(g * 0.16, 4);
	float mid = layered_noise(g * 0.9 + 11.0, 4);
	float dusk = smoothstep(0.0, 1.0, uv.x + 0.12 * (big - 0.5));
	float toward = mask(bent + SUN * 0.15, max(lod, 1.0)).r;
	float near_town = 1.0 - smoothstep(0.012, 0.035, upx);

	vec3 lit = vec3(0.0);
	vec3 plan = vec3(0.0);
	if (wet < 1.0) {
		if (forest + urban < 1.0) {
			lit = fields(g, big, mid, upx);
			lit *= 1.0 - 0.52 * smoothstep(0.25, 0.75, toward) * (1.0 - forest);
			float brush = 0.5 * smoothstep(0.12, 0.45, m.r) * (1.0 - forest);
			lit = mix(lit, vec3(0.20, 0.235, 0.14), brush);
		}
		if (forest > 0.0) {
			lit = mix(lit, woods(g, mid, toward, upx), forest);
		}
		if (urban > 0.0) {
			plan = streets(g, angle, centre);
			lit = mix(lit, town_ground(plan, centre, near_town), urban);
		}
		float raised = max(forest, urban * step(0.01, plan.y)) * detail;
		lit *= mix(1.0, 0.72 + 0.6 * top, raised) * (1.0 - 0.42 * wall * detail);
		vec2 relief_uv = (g - relief_rect.xy) / relief_rect.zw;
		float slope = textureLod(relief_tex, relief_uv, 0.0).r - relief_flat;
		lit *= clamp(1.0 + slope * 4.5, 0.45, 1.7);
		lit += vec3(0.16, 0.09, 0.03) * clamp(slope * 3.0, 0.0, 1.0);
		// Wet meadows along the waters and on the marshes.
		float meadow = max(0.45 * smoothstep(0.04, 0.35, mask(g, 1.6).a), 0.35 * m.b);
		lit = mix(lit, vec3(0.17, 0.215, 0.14), meadow * (1.0 - urban));
		lit *= mix(vec3(1.0, 0.82, 0.64), vec3(0.42, 0.52, 0.74), dusk);
	}
	if (water > 0.3) {
		vec3 bank = vec3(0.30, 0.28, 0.20) * mix(vec3(1.0, 0.82, 0.64), vec3(0.42, 0.52, 0.74), dusk);
		lit = mix(lit, bank, 0.55 * smoothstep(0.30, 0.48, water) * (1.0 - wet) * (1.0 - forest));
		vec3 sky = mix(vec3(0.47, 0.51, 0.54), vec3(0.26, 0.38, 0.54), smoothstep(0.0, 0.55, dusk));
		lit = mix(lit, water_colour(g, sky, toward, dusk, eye.y, upx), wet);
	}

	// Clouds drift over the land; their shadows lie away from the sun.
	vec2 drift = vec2(TIME * 0.02, 0.0) + 4.0;
	float shadow = smoothstep(0.52, 0.74, layered_noise((g - SUN * 0.9) * 0.23 + drift, 4));
	lit *= 1.0 - 0.42 * shadow * (1.0 - 0.4 * wet);

	float lamps = mix(0.85, 1.1, dusk);
	if (urban > 0.0) {
		float lights = town_lights(g, plan, angle, centre, wall, near_town);
		lit += LAMP * urban * lights * lamps * 0.85;
	}
	float glow = mask(g, 3.6).g;
	float halo = mask(g, 5.2).g;
	float haze = glow * glow * 0.42 + glow * 0.10 + halo * halo * 0.6 + halo * 0.20;
	lit += LAMP * haze * lamps * (1.0 - 0.35 * wet);

	vec2 above = ground + lean * 1.6;
	float puffs = 0.16 * (layered_noise(above * 1.7, 4) - 0.5);
	float cloud = smoothstep(0.55, 0.85, layered_noise(above * 0.23 + drift, 4) + puffs);
	vec3 cloud_colour = mix(vec3(0.66, 0.50, 0.42), vec3(0.22, 0.27, 0.38), dusk);
	lit = mix(lit, cloud_colour, cloud * mix(0.10, 0.36, smoothstep(0.012, 0.05, upx)));

	vec4 share = smoothstep(vec4(0.45), vec4(0.55), textureLod(country_tex, uv, 0.0));
	share *= 1.0 - wet;
	float closed = clamp(dot(share, country_closed), 0.0, 1.0);
	lit *= mix(vec3(1.0), vec3(0.97, 0.87, 0.86), closed);
	if (politics_on > 0.5) {
		for (int i = 0; i < 4; i++) {
			lit = mix(lit, country_tint[i].rgb, country_tint[i].a * share[i]);
		}
		float stripe = abs(fract((ground.x + ground.y) / 0.6) - 0.5);
		lit *= 1.0 - 0.22 * closed * (1.0 - smoothstep(0.10, 0.16, stripe));
	}

	// The land ends in the dark, the distance in haze, and the top bar stands on a dark sky.
	vec2 rim = min(uv, 1.0 - uv);
	lit *= smoothstep(0.0, 0.03, min(rim.x, rim.y) + 0.012 * (mid - 0.5));
	vec3 distance_colour = mix(vec3(0.52, 0.42, 0.38), vec3(0.24, 0.31, 0.42), dusk);
	float slant = smoothstep(0.95, 0.75, eye.y);  // seen from straight above nothing is distant
	lit = mix(lit, distance_colour, 0.42 * slant * smoothstep(0.55, 0.0, SCREEN_UV.y));
	lit = mix(lit, vec3(0.016, 0.09, 0.17), 0.8 * (1.0 - smoothstep(0.0, 0.15, SCREEN_UV.y)));
	ALBEDO = lit;
}
