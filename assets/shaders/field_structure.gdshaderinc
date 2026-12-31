// The structure inside a field on ULTRA (TASK-350; GDScript twin FieldStructure, values per kind in
// data/fields/crops.tres), readable from 200 m to some kilometres: moist hollows and dry knolls of
// the soil (their noise ignores the parcels, so a hollow runs on through the neighbours), uneven
// passes along the rows, and spots (lodged grain, gaps, tussocks). It takes the place of the soil
// patches (pv_patch_factor) and of the even stripes. Metre based and faded by the pixel footprint,
// so the ground near the camera, its far macro bake and the standing crops agree.

// Where the noises lie apart (FieldStructure.*_SALT); a parcel's own add its id.
const float FS_ZONE_SALT = 1.0;
const float FS_BAND_SALT = 11.0;
const float FS_SPOT_SALT = 301.0;
// Whole cells of the table.
const vec2 FS_SALT_STEP = vec2(17.0, 41.0);
// Cells of the table along a side.
const float FS_TABLE = 256.0;
// A pattern fades between these footprint / period ratios.
const float FS_FADE_FROM = 0.25;
const float FS_FADE_TO = 0.5;
// The turn between the noise lattices, so that no grid shows (cos, sin).
const vec2 FS_TURN = vec2(0.8192, 0.5736);
// The second zone octave's and the wide passes' period over the first ones'.
const float FS_ZONE_OCTAVE = 0.37;
const float FS_WIDE = 2.7;
// Noise seldom reaches its ends: the zones and the passes are spread by these factors.
const float FS_ZONE_GAIN = 2.8;
const float FS_PASS_GAIN = 1.7;
// The soft edge of a spot in noise values.
const float FS_SPOT_EDGE = 0.07;

// Per FieldParcels.Kind. x: strength of the soil zones, y: their size (m), z: contrast of the
// passes, w: width of a pass (m).
uniform vec4 fs_zone[10];
// x: length (m) over which a pass changes, y: noise value from which a spot shows (1: none),
// z: size of the spots (m), w: brightness factor in a spot.
uniform vec4 fs_spot[10];
// Colour factors (linear) of the moist (row 0) and the dry soil (row 1), a column per kind. As two
// uniform arrays they cost the terrain 0.5 to 0.8 ms a frame even where no field was drawn (RX 580).
uniform sampler2D fs_tones : filter_nearest, repeat_disable;
uniform sampler2D fs_table : filter_linear, repeat_enable;

float fs_keep(float foot_m, float period_m) {
	return 1.0 - smoothstep(FS_FADE_FROM, FS_FADE_TO, foot_m / period_m);
}

// Smooth value noise in -1 .. 1, two at once (red, green): FieldStructure.table() holds the lattice
// values and the sampler blends them, one read in place of eight hashes.
vec2 fs_noise2(vec2 p_m, float period_m, float salt) {
	vec2 q = p_m / period_m;
	vec2 i = floor(q);
	vec2 f = q - i;
	f = f * f * (3.0 - 2.0 * f);
	i += salt * FS_SALT_STEP;
	return 2.0 * textureLod(fs_table, (i + f + 0.5) / FS_TABLE, 0.0).rg - 1.0;
}

float fs_noise(vec2 p_m, float period_m, float salt) {
	return fs_noise2(p_m, period_m, salt).r;
}

// FieldStructure.zone: -1 (moist) .. 1 (dry) at `p_m`.
float fs_soil(vec2 p_m, float size_m, float foot_m) {
	vec2 bend = fs_noise2(p_m, 0.8 * size_m, FS_ZONE_SALT);
	vec2 q = p_m + 0.4 * size_m * bend;
	q = vec2(FS_TURN.x * q.x - FS_TURN.y * q.y, FS_TURN.y * q.x + FS_TURN.x * q.y);
	float fine_m = FS_ZONE_OCTAVE * size_m;
	float z = 0.65 * fs_noise(q, size_m, FS_ZONE_SALT + 2.0) * fs_keep(foot_m, size_m)
			+ 0.35 * fs_noise(q.yx, fine_m, FS_ZONE_SALT + 3.0) * fs_keep(foot_m, fine_m);
	return clamp(FS_ZONE_GAIN * z, -1.0, 1.0);
}

// FieldStructure.factor: the colour factor (linear) of a parcel `id` of `kind` at `p_m` (metres),
// its rows along `dir` (either way), for a pixel `foot_m` metres wide.
vec3 fs_factor(vec2 p_m, vec2 dir, int kind, int id, float foot_m) {
	vec4 zone = fs_zone[kind];
	vec4 spot = fs_spot[kind];
	vec3 k = vec3(1.0);
	if (zone.x > 0.0) {
		float z = fs_soil(p_m, zone.y, foot_m) * zone.x;
		k = mix(k, texelFetch(fs_tones, ivec2(kind, z < 0.0 ? 0 : 1), 0).rgb, abs(z));
	}
	if (zone.z > 0.0) {
		if (dir.y < -1e-4 || (abs(dir.y) <= 1e-4 && dir.x < 0.0)) {
			dir = -dir;
		}
		float along = dot(p_m, dir) / spot.x;
		float across = dot(p_m, vec2(-dir.y, dir.x));
		float salt = FS_BAND_SALT + float(id) * 2.0;
		float wide_m = FS_WIDE * zone.w;
		float b = 0.5 * fs_noise(vec2(along, across / zone.w), 1.0, salt) * fs_keep(foot_m, zone.w)
				+ 0.5 * fs_noise(vec2(along, across / wide_m), 1.0, salt + 1.0) * fs_keep(foot_m, wide_m);
		k *= 1.0 + zone.z * clamp(FS_PASS_GAIN * b, -1.0, 1.0);
	}
	if (spot.y < 1.0) {
		float s = 0.5 + 0.5 * fs_noise(p_m, spot.z, FS_SPOT_SALT + float(id));
		float in_spot = smoothstep(spot.y - FS_SPOT_EDGE, spot.y + FS_SPOT_EDGE, s);
		k *= mix(1.0, spot.w, in_spot * fs_keep(foot_m, spot.z));
	}
	return k;
}
