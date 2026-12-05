// Per-parcel variation of the `true` farmland look (TASK-250b; GDScript twins in CropLook, tested
// in tests/unit/test_parcel_variation.gd, values from the CropCatalog): a hashed tone and
// saturation shift per parcel id, soil / moisture patches of 5-50 m inside a parcel, the
// tramline tracks, and the tractor entrance gaps along a parcel's track edges. Included by
// terrain_material.gdshaderinc (the ground and its far macro bake) and crop_plants.gdshader (the
// standing plants take the same shift and patches as the ground under them). Integer hashes only,
// so the GDScript reference gives the same values.

// Hash salts (CropLook.*_SALT).
const uint PV_TONE_SALT = 9809u; // 0x2651
const uint PV_SATURATION_SALT = 9810u; // 0x2652
const uint PV_PATCH_SALT = 9811u; // 0x2653
const uint PV_ENTRANCE_SALT = 9812u; // 0x2654
// Hash constants (CropLook._hash).
const uint PV_MUL_A = 2654435761u;
const uint PV_MUL_B = 2246822519u;
const uint PV_ADD_B = 2135587861u;
const uint PV_MIX_A = 739982445u;
const uint PV_MIX_B = 695872825u;
// Anti-aliasing tuning, not balance (CropLook.AA_* twins): a patch octave fades between these
// footprint / period ratios, a tramline between these footprint / track-width ratios, the grass
// margin between these multiples of its width, the headland and the entrance gaps between these
// multiples of their size; zone steps are smoothed over this share of the footprint each side.
const float PV_PATCH_FADE_FROM = 0.25;
const float PV_PATCH_FADE_TO = 0.5;
const float PV_TRAM_FADE_FROM = 0.35;
const float PV_TRAM_FADE_TO = 0.7;
const float PV_MARGIN_FADE_FROM = 2.0;
const float PV_MARGIN_FADE_TO = 4.0;
const float PV_STRIP_FADE_FROM = 0.5;
const float PV_STRIP_FADE_TO = 1.0;
const float PV_EDGE_AA = 0.5;
// The edge kind code of a track edge (1 + ImportedMap.PARCEL_EDGE_TRACK).
const float PV_EDGE_TRACK = 2.0;

// Per-parcel tone (brightness factor +-) and saturation (factor +-) shift bounds.
uniform vec2 pv_shift = vec2(0.1, 0.15);
// Soil / moisture patches: brightness amplitude (+-), the fine and coarse noise periods in metres,
// the coarse octave's share.
uniform float pv_patch = 0.2;
uniform vec2 pv_patch_periods_m = vec2(11.0, 37.0);
uniform float pv_patch_coarse = 0.6;
// Entrance gaps: gap width and the length of track edge per possible gap (metres), the chance a
// stretch has one.
uniform vec3 pv_entrance = vec3(7.0, 220.0, 0.7);

// CropLook.parcel_hash: a 32-bit integer hash of (a, b).
uint pv_hash(uint a, uint b) {
	uint h = (a * PV_MUL_A) ^ ((b + PV_ADD_B) * PV_MUL_B);
	h ^= h >> 15u;
	h *= PV_MIX_A;
	h ^= h >> 12u;
	h *= PV_MIX_B;
	h ^= h >> 15u;
	return h;
}

// CropLook.hash01: the hash as a float in [0, 1).
float pv_hash01(uint a, uint b) {
	return float(pv_hash(a, b) >> 8u) / 16777216.0;
}

// CropLook.parcel_shift: (tone, saturation) shift of parcel `id`.
vec2 pv_parcel_shift(int id) {
	uint u = uint(id);
	return vec2(
			(2.0 * pv_hash01(u, PV_TONE_SALT) - 1.0) * pv_shift.x,
			(2.0 * pv_hash01(u, PV_SATURATION_SALT) - 1.0) * pv_shift.y);
}

// CropLook.apply_shift: `c` (linear) brightened by the tone shift, its saturation scaled by
// `saturation` x (1 + saturation shift).
vec3 pv_apply_shift(vec3 c, vec2 shift, float saturation) {
	c *= 1.0 + shift.x;
	return mix(vec3(dot(c, vec3(0.2126, 0.7152, 0.0722))), c, saturation * (1.0 + shift.y));
}

// CropLook.lattice: the value of lattice point `c` for `salt`, in [0, 1).
float pv_lattice(ivec2 c, uint salt) {
	return pv_hash01(pv_hash(uint(c.x), uint(c.y)), salt);
}

// CropLook.value_noise: smooth value noise of period `period_m` at `p_m` (metres), in [0, 1].
float pv_value_noise(vec2 p_m, float period_m, uint salt) {
	vec2 q = p_m / period_m;
	vec2 i = floor(q);
	vec2 f = q - i;
	f = f * f * (3.0 - 2.0 * f);
	ivec2 c = ivec2(i);
	float a = mix(pv_lattice(c, salt), pv_lattice(c + ivec2(1, 0), salt), f.x);
	float b = mix(pv_lattice(c + ivec2(0, 1), salt), pv_lattice(c + ivec2(1, 1), salt), f.x);
	return mix(a, b, f.y);
}

// CropLook.patch_factor: the brightness factor of the soil / moisture patches of parcel `id` at
// `p_m` (metres), each octave faded out once the pixel footprint `foot_m` covers a quarter of its
// period (no shimmer far away; the bake's 2 m texels keep both).
float pv_patch_factor(vec2 p_m, int id, float foot_m) {
	uint salt = PV_PATCH_SALT + uint(id) * 2u;
	float fine = 2.0 * pv_value_noise(p_m, pv_patch_periods_m.x, salt) - 1.0;
	float coarse = 2.0 * pv_value_noise(p_m, pv_patch_periods_m.y, salt + 1u) - 1.0;
	fine *= 1.0 - smoothstep(PV_PATCH_FADE_FROM, PV_PATCH_FADE_TO, foot_m / pv_patch_periods_m.x);
	coarse *= 1.0 - smoothstep(PV_PATCH_FADE_FROM, PV_PATCH_FADE_TO, foot_m / pv_patch_periods_m.y);
	return 1.0 + pv_patch * mix(fine, coarse, pv_patch_coarse);
}

// CropLook.tram_factor: the brightness factor of the tramlines at `across_m` (metres across the
// rows): a pair of tracks (`geometry`: gauge, track width) every `tram_m` metres, `row_m` the row
// spacing (the plants leave a quarter row more empty), `dark` the factor on a track. Where a track
// spans under ~2 px (`foot_m` across the rows) it fades to the tracks' mean, so the far macro and
// the near ground keep the same average.
float pv_tram_factor(float across_m, float tram_m, float row_m, vec2 geometry, float dark, float foot_m) {
	float half_track = 0.5 * geometry.y + 0.25 * row_m;
	float track_d = abs(mod(across_m + 0.5 * tram_m, tram_m) - 0.5 * tram_m);
	float in_track = 1.0 - smoothstep(half_track - foot_m, half_track + foot_m, abs(track_d - 0.5 * geometry.x));
	float visible = 1.0 - smoothstep(PV_TRAM_FADE_FROM, PV_TRAM_FADE_TO, foot_m / (2.0 * half_track));
	float mean = 1.0 - (1.0 - dark) * min(4.0 * half_track / tram_m, 1.0);
	return mix(mean, mix(1.0, dark, in_track), visible);
}

// CropLook.entrance_offset: the distance (metres along a track edge of direction code
// `angle_code`) from `along_m` to the centre of parcel `id`'s entrance gap in its stretch, or 1e6
// when the stretch has none: one gap of pv_entrance.x metres at a hashed place in the middle half
// of every pv_entrance.y stretch that the hash keeps.
float pv_entrance_offset(int id, int angle_code, float along_m) {
	float cell_m = pv_entrance.y;
	float cell = floor(along_m / cell_m);
	uint key = pv_hash(pv_hash(uint(id), uint(angle_code)), uint(int(cell)));
	if (pv_hash01(key, PV_ENTRANCE_SALT) >= pv_entrance.z) {
		return 1e6;
	}
	float centre = (cell + 0.25 + 0.5 * pv_hash01(key, PV_ENTRANCE_SALT + 1u)) * cell_m;
	return abs(along_m - centre);
}

// CropLook.headland_keep: the headland shows while a pixel covers under half the strip.
float pv_headland_keep(float foot_m, float headland_m) {
	return 1.0 - smoothstep(PV_STRIP_FADE_FROM * headland_m, PV_STRIP_FADE_TO * headland_m, foot_m);
}

// CropLook.headland_weight: inside the headland strip (`edge_m` metres from the edge), an
// anti-aliased step of the footprint's width.
float pv_headland_weight(float edge_m, float foot_m, float headland_m) {
	float aa = PV_EDGE_AA * foot_m;
	return 1.0 - smoothstep(headland_m - aa, headland_m + aa, edge_m);
}

// CropLook.margin_weight: inside the grass margin, anti-aliased, faded where a pixel covers more
// than twice the margin.
float pv_margin_weight(float edge_m, float foot_m, float margin_m) {
	float aa = PV_EDGE_AA * foot_m;
	return (1.0 - smoothstep(margin_m - aa, margin_m + aa, edge_m))
			* (1.0 - smoothstep(PV_MARGIN_FADE_FROM * margin_m, PV_MARGIN_FADE_TO * margin_m, foot_m));
}

// CropLook.entrance_weight: how much of the bare soil of an entrance gap shows at `along_m` /
// `edge_m` metres along / from an edge of kind code `edge_kind` (only a track edge has gaps): soft
// ends along the edge and at the headland depth (PV_EDGE_AA x the footprint), faded where a pixel
// covers half the smaller of the gap's width and depth.
float pv_entrance_weight(
		int id, int angle_code, float along_m, float edge_kind, float edge_m, float foot_m,
		float headland_m) {
	if (abs(edge_kind - PV_EDGE_TRACK) > 0.5) {
		return 0.0;
	}
	float aa = PV_EDGE_AA * foot_m;
	float half_w = 0.5 * pv_entrance.x;
	float offset = pv_entrance_offset(id, angle_code, along_m);
	float size = min(pv_entrance.x, headland_m);
	return (1.0 - smoothstep(half_w - aa, half_w + aa, offset))
			* (1.0 - smoothstep(headland_m - aa, headland_m + aa, edge_m))
			* (1.0 - smoothstep(PV_STRIP_FADE_FROM * size, PV_STRIP_FADE_TO * size, foot_m));
}

// CropLook.edge_zone == HEADLAND: the rows run along the edge (measured from it).
bool pv_headland_rows(float edge_m, float margin_m, float headland_m) {
	return edge_m >= margin_m && edge_m < headland_m;
}
