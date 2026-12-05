// Per-crop materials and ground variants (TASK-250c; GDScript twins in CropMaterial, tested in
// tests/unit/test_crop_material.gd, values from the CropCatalog). Included by
// terrain_material.gdshaderinc (the ground and its far macro bake) after
// parcel_variation.gdshaderinc and the ground arrays (albedo_height, normal_rough_ao).
// - Ground variants: the second photoscan of each ground layer mixes in by a value noise of
//   cm_variant_period_m metres (5-50 m), brought to its base layer's mean by variant_gain.
// - Crop surfaces: a photoscan per kind in the ground arrays (TerrainTextures.CROP_SURFACES),
//   sampled in the rows' frame, divided by its mean (near and far keep the same colour), faded out
//   by camera distance (crop_surface_fade_m).
// - Irregularity: the rows wander across, clods / straw / tufts vary the brightness.
// - Relief: an asymmetric row profile tilts the normal (a light and a shade face under a low sun).
// - Meadow: olive / ochre tufts with darker hollows, white / pink flower specks.
// Every pattern fades to its mean where a pixel covers it, so the 2 m texels of the bake agree.

// Hash salts (CropMaterial.*_SALT) and the lattice offset per salt unit (CropMaterial.SALT_OFFSET).
const uint CM_VARIANT_SALT = 151745u; // 0x250C1
const uint CM_SURFACE_SALT = 151746u; // 0x250C2
const uint CM_JITTER_SALT = 151747u; // 0x250C3
const uint CM_CLOD_SALT = 151748u; // 0x250C4
const uint CM_TUFT_SALT = 151749u; // 0x250C5
const uint CM_FLOWER_SALT = 151750u; // 0x250C6
const vec2 CM_SALT_OFFSET = vec2(41.3, 17.9);
// Shape constants (CropMaterial twins): row wander length, grain octave fade and fine share,
// ochre band, tint and far share, flower cell, radius and fade.
const float CM_JITTER_ALONG_M = 1.6;
const float CM_GRAIN_FADE_FROM = 0.25;
const float CM_GRAIN_FADE_TO = 0.5;
const float CM_GRAIN_FINE = 0.43;
const vec2 CM_OCHRE_BAND = vec2(0.55, 0.8);
const vec3 CM_OCHRE = vec3(1.12, 1.0, 0.72);
const float CM_OCHRE_MEAN = 0.237;
const float CM_FLOWER_CELL_M = 0.45;
const float CM_FLOWER_RADIUS_M = 0.09;
const float CM_FLOWER_FADE_FROM = 0.5;
const float CM_FLOWER_FADE_TO = 1.0;

// Ground variants (CropMaterial.bind_variants): on with anti-tiling; the variants' repeats (world
// units, near and far pattern) and their gain to the base layer's mean albedo.
uniform bool ground_variants = false;
uniform float cm_variant_period_m = 19.0;
uniform vec2 cm_variant_band = vec2(0.45, 0.55);
uniform float variant_repeat[7];
uniform float variant_repeat_far[7];
uniform vec3 variant_gain[7];
// Crop materials (CropMaterial.bind; `true` look only). Per FieldParcels kind:
//   crop_surface: array layer of the scan (< 0: none), its repeat (m), albedo strength, share on
//                 the plant rows;
//   crop_relief:  scan normal strength, row relief (ridge height / spacing), asymmetry, sheen;
//   crop_grain:   raw roughness, irregularity (+-), its cell (m), flower share;
//   crop_flower / crop_flower_2: the two flower colours (linear); crop_scan_rows: 1 = the scan
//   carries the rows (the procedural rows fade where it shows).
uniform bool crop_material_on = false;
uniform vec4 crop_surface[10];
uniform vec4 crop_relief[10];
uniform vec4 crop_grain[10];
uniform vec3 crop_flower[10];
uniform vec3 crop_flower_2[10];
uniform float crop_scan_rows[10];
// Per crop surface (TerrainTextures.CROP_SURFACES): mean linear albedo, sampled band along the
// rows (u start, width; mirrored when the width is under 1).
uniform vec3 crop_surface_mean[3];
uniform vec2 crop_surface_band[3];
// Scans full below x, gone from y (camera distance, metres).
uniform vec2 crop_surface_fade_m = vec2(40.0, 80.0);
// The fine detail (row wander, clods, tufts, flowers) full below x, skipped from y (metres).
uniform vec2 crop_detail_fade_m = vec2(60.0, 90.0);

// CropMaterial.detail_keep: how much of the fine detail shows at camera distance `view_m`.
float cm_detail_keep(float view_m) {
	return 1.0 - smoothstep(crop_detail_fade_m.x, crop_detail_fade_m.y, view_m);
}

// CropMaterial.hash01: a lattice point's value in [0, 1) for `salt`. A float hash (hash12 of the
// lattice point moved by the salt): every terrain pixel evaluates it, and 32-bit integer
// multiplies cost the target GPU four times a float one; the GDScript twin matches it to float
// precision, not bit for bit.
float cm_hash01(ivec2 c, uint salt) {
	vec2 p = vec2(c) + float(salt & 1023u) * CM_SALT_OFFSET;
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

// CropMaterial.value_noise: smooth value noise of period `period_m` at `p_m`, in [0, 1].
float cm_value_noise(vec2 p_m, float period_m, uint salt) {
	vec2 q = p_m / period_m;
	vec2 i = floor(q);
	vec2 f = q - i;
	f = f * f * (3.0 - 2.0 * f);
	ivec2 c = ivec2(i);
	float a = mix(cm_hash01(c, salt), cm_hash01(c + ivec2(1, 0), salt), f.x);
	float b = mix(cm_hash01(c + ivec2(0, 1), salt), cm_hash01(c + ivec2(1, 1), salt), f.x);
	return mix(a, b, f.y);
}

// CropMaterial.variant_weight: the weight of the second variant (or scan sample) at `p_m`.
float cm_variant_weight(vec2 p_m, uint salt) {
	return smoothstep(cm_variant_band.x, cm_variant_band.y, cm_value_noise(p_m, cm_variant_period_m, salt));
}

// CropMaterial.row_jitter: how far (metres, across) the rows wander.
float cm_row_jitter(float along_m, float across_m, float spacing_m, float irregularity) {
	vec2 p = vec2(along_m, across_m * CM_JITTER_ALONG_M / (3.0 * spacing_m));
	return (2.0 * cm_value_noise(p, CM_JITTER_ALONG_M, CM_JITTER_SALT) - 1.0) * 0.5 * irregularity * spacing_m;
}

// CropMaterial.grain: two value-noise octaves in [-1, 1], each faded out as the footprint covers a
// quarter of its cell.
float cm_grain(vec2 p_m, float cell_m, float foot_m, uint salt) {
	float fine_m = cell_m * CM_GRAIN_FINE;
	float coarse_k = 1.0 - smoothstep(CM_GRAIN_FADE_FROM, CM_GRAIN_FADE_TO, foot_m / cell_m);
	float fine_k = 1.0 - smoothstep(CM_GRAIN_FADE_FROM, CM_GRAIN_FADE_TO, foot_m / fine_m);
	float g = 0.0;
	if (coarse_k > 0.0) {
		g += 0.6 * coarse_k * (2.0 * cm_value_noise(p_m, cell_m, salt) - 1.0);
	}
	if (fine_k > 0.0) {
		g += 0.4 * fine_k * (2.0 * cm_value_noise(p_m, fine_m, salt + 1u) - 1.0);
	}
	return g;
}

// CropMaterial.clod_factor: the brightness factor of clods / straw / tufts.
float cm_clod_factor(vec2 p_m, float cell_m, float amplitude, float foot_m) {
	return 1.0 + amplitude * cm_grain(p_m, cell_m, foot_m, CM_CLOD_SALT);
}

// CropMaterial.row_slope: slope (height per metre across) of the asymmetric row ridges, faded
// like the rows (ft: footprint / spacing).
float cm_row_slope(float across_m, float spacing_m, float relief, float asym, float ft, vec2 fade) {
	float t = fract(across_m / spacing_m);
	float crest = 0.5 * (1.0 + asym);
	float slope = t < crest ? relief / crest : -relief / (1.0 - crest);
	return slope * (1.0 - smoothstep(fade.x, fade.y, ft));
}

// CropMaterial.sheen_factor.
float cm_sheen(float plant, float frac, float sheen) {
	return 1.0 + sheen * (plant - frac);
}

// CropMaterial.tuft_factor: the meadow's tuft colour factor.
vec3 cm_tuft(vec2 p_m, float cell_m, float amplitude, float foot_m) {
	float keep = 1.0 - smoothstep(CM_GRAIN_FADE_FROM, CM_GRAIN_FADE_TO, foot_m / cell_m);
	float g = cm_grain(p_m, cell_m, foot_m, CM_TUFT_SALT);
	float ochre_k = CM_OCHRE_MEAN;
	if (keep > 0.0) {
		ochre_k = mix(CM_OCHRE_MEAN, smoothstep(CM_OCHRE_BAND.x, CM_OCHRE_BAND.y, cm_value_noise(p_m, cell_m, CM_TUFT_SALT)), keep);
	}
	return mix(vec3(1.0), CM_OCHRE, ochre_k) * (1.0 + amplitude * g);
}

// CropMaterial.tuft_factor far away: the ochre at its mean share, no brightness swing.
vec3 cm_tuft_mean() {
	return mix(vec3(1.0), CM_OCHRE, CM_OCHRE_MEAN);
}

// CropMaterial.flower_weight far away: the mean covered share, the colours half and half.
vec2 cm_flower_mean(float share) {
	return vec2(share * PI * CM_FLOWER_RADIUS_M * CM_FLOWER_RADIUS_M / (CM_FLOWER_CELL_M * CM_FLOWER_CELL_M), 0.5);
}

// CropMaterial.flower_weight: (weight, colour pick) of the flower specks.
vec2 cm_flower(vec2 p_m, float share, float foot_m) {
	if (share <= 0.0) {
		return vec2(0.0);
	}
	float mean = share * PI * CM_FLOWER_RADIUS_M * CM_FLOWER_RADIUS_M / (CM_FLOWER_CELL_M * CM_FLOWER_CELL_M);
	float visible = 1.0 - smoothstep(CM_FLOWER_FADE_FROM, CM_FLOWER_FADE_TO, foot_m / (2.0 * CM_FLOWER_RADIUS_M));
	if (visible <= 0.0) {
		return vec2(mean, 0.5);
	}
	vec2 q = p_m / CM_FLOWER_CELL_M;
	ivec2 cell = ivec2(floor(q));
	float pick = cm_hash01(cell, CM_FLOWER_SALT + 3u) >= 0.5 ? 1.0 : 0.0;
	float speck = 0.0;
	if (cm_hash01(cell, CM_FLOWER_SALT) < share) {
		float r = CM_FLOWER_RADIUS_M / CM_FLOWER_CELL_M;
		vec2 centre = vec2(cell) + vec2(r) + (1.0 - 2.0 * r) * vec2(cm_hash01(cell, CM_FLOWER_SALT + 1u), cm_hash01(cell, CM_FLOWER_SALT + 2u));
		float d = length(q - centre) * CM_FLOWER_CELL_M;
		float aa = 0.5 * foot_m;
		speck = 1.0 - smoothstep(CM_FLOWER_RADIUS_M - aa, CM_FLOWER_RADIUS_M + aa, d);
	}
	return vec2(mix(mean, speck, visible), mix(0.5, pick, visible));
}

// The u coordinate of a crop surface scan along the rows: plain repeat, or with a band narrower
// than the scan mirrored back and forth inside it (seamless along the rows).
float cm_band_u(float u, vec2 band) {
	if (band.y >= 1.0) {
		return u;
	}
	float s = u / band.y;
	return band.x + band.y * abs(fract(s * 0.5) * 2.0 - 1.0);
}

// What a crop surface scan gives at a point: the albedo over its mean, the tangent normal tilt in
// the rows' frame (x along, y across), and raw roughness / AO.
struct CropScan {
	vec3 albedo_k;
	vec2 tilt;
	vec2 rough_ao;
};

// Samples crop surface scan `layer` (array layer; `s` its CROP_SURFACES index) at (along, across)
// metres with their screen derivatives, two samples mixed by the variant noise at `p_m` (the second
// offset along the rows), so the repeat does not show.
CropScan cm_scan(int layer, int s, float size_m, vec2 coord_m, vec2 dx_m, vec2 dy_m, vec2 p_m) {
	vec2 band = crop_surface_band[s];
	float inv = 1.0 / size_m;
	vec2 dx = dx_m * inv;
	vec2 dy = dy_m * inv;
	float w = cm_variant_weight(p_m, CM_SURFACE_SALT);
	vec4 a = vec4(0.0);
	vec4 n = vec4(0.0);
	for (int k = 0; k < 2; k++) {
		float f = k == 0 ? 1.0 - w : w;
		if (f > 0.0) {
			vec2 uv = coord_m * inv + (k == 0 ? vec2(0.0) : vec2(0.37, 0.5));
			vec3 c = vec3(cm_band_u(uv.x, band), uv.y, float(layer));
			a += textureGrad(albedo_height, c, dx, dy) * f;
			n += textureGrad(normal_rough_ao, c, dx, dy) * f;
		}
	}
	CropScan scan;
	scan.albedo_k = a.rgb / crop_surface_mean[s];
	// OpenGL green points to -v (here: -across).
	scan.tilt = vec2(n.r * 2.0 - 1.0, -(n.g * 2.0 - 1.0));
	scan.rough_ao = n.ba;
	return scan;
}
