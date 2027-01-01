// Procedural camouflage with used-steel weathering (TASK-029, TASK-062), shared by camo.gdshader
// (one material per part) and unit_paint.gdshader (TASK-232: the merged parts of a unit model, one
// paint per vertex). Port of GLSL_NOISE / camo() in docs/design/v2/game_screen.scene.js and of the
// paint of the model detail study (docs/design/showcase/showcase_paint.gdshader.txt).
// Pattern mode 0 = hard-edged blotches, 1 = digital (pixel squares, e.g. Russian EMR).
//
// The weathering reads the vertex mask the mesh helpers write (ADR 0012): COLOR.r = chamfer / edge
// (paint wear), COLOR.g = openness (1 open, towards 0 in cavities), COLOR.b = per-part tint seed.
// All noise terms fade to their mean once a cell is smaller than ~1 px (see n3l), so the fine
// wear and grain do not shimmer at battle distance.

// The paint's parameters (camo.gdshader's uniforms; colours linear).
struct CamoPaint {
	vec3 color_a;
	vec3 color_b;
	vec3 color_c;
	float pattern_scale;
	float base_roughness;
	float metallic;
	int pattern_mode;
	float pattern_contrast;
	float digital_cells;
	vec3 wear_color;
	float wear_amount;
	float tint_amount;
	vec3 dust_color;
	float dust_amount;
	vec3 mud_color;
	float mud_height;
	float mud_amount;
	float ground_ao_height;
	float streak_amount;
	float fade;
	float fabric;
	float fabric_relief;
	float mask_ao;
};

float h3(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float n3(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(h3(i), h3(i + vec3(1.0, 0.0, 0.0)), f.x),
			mix(h3(i + vec3(0.0, 1.0, 0.0)), h3(i + vec3(1.0, 1.0, 0.0)), f.x), f.y),
		mix(mix(h3(i + vec3(0.0, 0.0, 1.0)), h3(i + vec3(1.0, 0.0, 1.0)), f.x),
			mix(h3(i + vec3(0.0, 1.0, 1.0)), h3(i + vec3(1.0, 1.0, 1.0)), f.x), f.y),
		f.z);
}

// Value noise that fades to 0.5 as its cell size (1 / frequency) approaches the pixel size;
// `px` = change of the scaled coordinate per screen pixel.
// Cells below a pixel skip the noise entirely (the cost drops with distance).
float n3l(vec3 q, float px) {
	float w = 1.0 - smoothstep(0.3, 0.9, px);
	if (w <= 0.0) {
		return 0.5;
	}
	return mix(0.5, n3(q), w);
}

float fb(vec3 p) {
	return n3(p) * 0.55 + n3(p * 2.07) * 0.3 + n3(p * 4.3) * 0.15;
}

float fbl(vec3 q, float px) {
	return n3l(q, px) * 0.55 + n3l(q * 2.07, px * 2.07) * 0.3 + n3l(q * 4.3, px * 4.3) * 0.15;
}

// The paint `c` at the model-space point `p` (the part's vertex + its offset in the model, so the
// pattern and the mud line run on across parts) with the model-space normal's y `nrm_y`, the
// vertex mask `color`, the unit's `wear_seed` and wreck `burnt` (0..1). `vertex` is the fragment's
// VERTEX; `normal` the NORMAL (bumped for fabric). Outputs as the fragment built-ins; `rim`, `ao`
// and `ao_light` keep their defaults (0, 1, 0) unless fabric / mask_ao ask for them.
void camo_shade(
		CamoPaint c, vec3 p, float nrm_y, vec4 color, float wear_seed, float burnt, vec3 vertex,
		inout vec3 normal, out vec3 albedo, out float roughness, out float metallic_out,
		out float rim, out float ao, out float ao_light) {
	vec3 fw = fwidth(p);
	float px = max(max(fw.x, fw.y), fw.z);
	vec3 col = c.color_a;
	if (c.pattern_mode == 1) {
		vec3 q = floor(p * c.pattern_scale * c.digital_cells) / c.digital_cells;
		float ca = fb(q);
		float cb = fb(q * 1.27 + vec3(17.0, 3.0, 9.0));
		col = mix(col, c.color_b, smoothstep(0.52, 0.55, ca));
		col = mix(col, c.color_c, smoothstep(0.6, 0.63, cb));
	} else {
		vec3 q = p * c.pattern_scale;
		float pq = px * c.pattern_scale;
		vec3 warp = vec3(fbl(q * 0.8 + 3.1, pq * 0.8), fbl(q * 0.8 + 7.7, pq * 0.8), fbl(q * 0.8 + 1.3, pq * 0.8)) - 0.5;
		q += warp * 1.1;
		float na = fbl(q, pq);
		float nb = fbl(q * 1.15 + vec3(11.0, 5.0, 23.0), pq * 1.15);
		float aa = fwidth(na) * 0.75 + 0.002;
		float ab = fwidth(nb) * 0.75 + 0.002;
		col = mix(col, c.color_b, smoothstep(0.52 - aa, 0.52 + aa, na));
		col = mix(col, c.color_c, smoothstep(0.585 - ab, 0.585 + ab, nb));
	}
	col = mix((c.color_a + c.color_b + c.color_c) / 3.0, col, c.pattern_contrast);
	col = mix(col, vec3(dot(col, vec3(0.3, 0.59, 0.11))), c.fade);
	col *= 1.0 + (color.b - 0.5) * c.tint_amount;

	// Weathering noises are offset per unit.
	vec3 s = p + vec3(7.13, 3.71, 11.3) * wear_seed;
	float grain = n3l(s * 260.0, px * 260.0);
	col *= (0.92 + 0.16 * fbl(s * 22.0, px * 22.0)) * (0.98 + 0.04 * grain);

	float vertical = 1.0 - abs(nrm_y);
	float streak = n3l(vec3(s.x * 180.0, s.y * 12.0, s.z * 180.0), px * 180.0);
	col *= 1.0 - vertical * smoothstep(0.55, 0.85, streak) * c.streak_amount;

	// Edge wear: chips on the chamfer bands. Far away the chips average out to a lighter edge.
	float chip = n3l(s * 320.0, px * 320.0) * 0.6 + n3l(s * 900.0, px * 900.0) * 0.4;
	float chipped = smoothstep(0.73 - c.wear_amount * 0.12, 0.77 - c.wear_amount * 0.1, chip);
	float near = 1.0 - smoothstep(0.3, 0.9, px * 320.0);
	float worn = clamp(c.wear_amount * 4.0, 0.0, 1.0);
	col *= 1.0 + color.r * worn * 0.12 * (0.5 + n3l(s * 120.0, px * 120.0));
	float wear = color.r * mix(0.3, chipped, near) * worn;
	col = mix(col, c.wear_color, wear * 0.75);

	col *= mix(0.42, 1.0, color.g);
	col *= mix(0.72, 1.0, smoothstep(0.0, c.ground_ao_height, p.y));

	float up = smoothstep(0.45, 0.95, nrm_y);
	float dust = up * smoothstep(0.3, 0.8, fbl(s * 25.0, px * 25.0) * 0.7 + fbl(s * 90.0, px * 90.0) * 0.3) * c.dust_amount;
	col = mix(col, c.dust_color, dust * 0.45);
	float mud = clamp(smoothstep(c.mud_height, 0.0, p.y) * (0.35 + 0.65 * fbl(s * 80.0, px * 80.0)) * c.mud_amount, 0.0, 1.0);
#ifdef SCENE_LOOK
	if (c.fabric <= 0.0 && c.mud_amount > 0.0) {
		// the battle look (TASK-317f): earth caked on the running gear up to ~0.7 m, spatter up to
		// ~1.4 m and a film of dust on the sides above it (model space is 0.1 per metre).
		float lumps = fbl(s * 24.0, px * 24.0);
		float caked = 1.0 - smoothstep(0.045, 0.085, p.y + (lumps - 0.5) * 0.06);
		float spatter = (1.0 - smoothstep(0.06, 0.15, p.y)) * smoothstep(0.52, 0.66, fbl(s * 70.0, px * 70.0));
		col = mix(col, c.dust_color, (1.0 - smoothstep(0.08, 0.2, p.y)) * vertical * 0.3);
		mud = max(mud, clamp(max(caked * (0.65 + 0.5 * lumps), spatter * 0.75), 0.0, 0.95));
	}
#endif
	col = mix(col, c.mud_color, mud * 0.85);

	float rough = clamp(c.base_roughness + (grain - 0.5) * 0.2 - wear * 0.25 + dust * 0.15 + mud * 0.1, 0.05, 1.0);
	float metal = mix(c.metallic, 0.55, wear * 0.5);
	if (burnt > 0.0) {
		// Charred black with noisy rusty-brown patches; the camo pattern stays faintly visible (10
		// %).
		float patches = smoothstep(0.6, 0.8, fbl(s * 14.0, px * 14.0));
		vec3 char_col = mix(vec3(0.0123, 0.0109, 0.0097), vec3(0.0685, 0.0273, 0.0130), patches);
		col = mix(col, char_col + col * 0.1, burnt * 0.9);
		rough = mix(rough, 0.95, burnt);
		metal = mix(metal, 0.05, burnt);
	}

	rim = 0.0;
	if (c.fabric > 0.0) {
		// Bump from a height field in model units (Mikkelsen's surface-gradient bump mapping, no
		// tangents needed): creases ~3 cm apart across the limbs, the weave at ~5 mm.
		vec3 m = p * 10.0;
		float pm = px * 10.0;
		float crease = fbl(vec3(m.x * 14.0, m.y * 34.0, m.z * 14.0), pm * 34.0);
		float weave = n3l(m * 190.0, pm * 190.0);
		float h = crease * 0.75 + weave * 0.25;
		vec3 dpdx = dFdx(vertex);
		vec3 dpdy = dFdy(vertex);
		float to_view = length(dpdx) / max(length(dFdx(p)), 1e-9);
		vec3 r1 = cross(dpdy, normal);
		vec3 r2 = cross(normal, dpdx);
		float det = dot(dpdx, r1);
		vec3 grad = sign(det) * (dFdx(h) * r1 + dFdy(h) * r2) * c.fabric_relief * to_view;
		normal = normalize(abs(det) * normal - c.fabric * grad);
		rim = 0.3 * c.fabric;
		rough = min(rough + 0.03, 1.0);
	}
	ao = 1.0;
	ao_light = 0.0;
	if (c.mask_ao > 0.0) {
		ao = mix(1.0, color.g, c.mask_ao);
		ao_light = 0.5 * c.mask_ao;
	}
	albedo = col;
	roughness = rough;
	metallic_out = metal;
}
