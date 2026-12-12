// Where the standing crops of the real-scale farmland grow (TASK-217d, ADR 0033): the GLSL twin of
// CropPlantRules (src/presentation/crop_plant_rules.gd, the reference the tests use), included by
// crop_plants.gdshader. A row segment is a pure function of its grid cell (vegetation_hash) and
// the map textures ShrubRules.bind binds (habitat codes, parcels, lattice heights). Metres
// everywhere except the cell grid (world units). tests/unit/test_crop_plant_rules.gd checks the
// constants below against the GDScript ones. Change both together. Also the rules of the compute
// pass crop_cells.glsl (TASK-249, SCATTER_COMPUTE: it includes shrub_rules itself and declares the
// uniforms below in its storage block, CropPlantField.CROP_FIELDS).

// A compute pass (.glsl: Godot does not resolve nested includes there) includes it itself.
#ifndef SCATTER_COMPUTE
#include "res://assets/shaders/shrub_rules.gdshaderinc"
#include "res://assets/shaders/building_mask.gdshaderinc"
#endif

const uint CROP_ROW_SALT = 23553u; // 0x5C01
const uint CROP_SEGMENT_SALT = 23554u; // 0x5C02
const int CROP_PART_KEEP = 0;
const int CROP_PART_JITTER = 2;
const int CROP_PART_HEIGHT = 3;
const int CROP_PART_VARIATION = 4;
const int CROP_PART_LEAN = 5;
const int CROP_PART_MIRROR = 6;
const int CROP_PART_TINT = 7;
const float CROP_TRACK_PAD = 0.25;
const int CROP_PARCEL_NONE = 0;
const int CROP_PARCEL_MEADOW = 7;
const int CROP_PARCEL_BALK = 8;
const int CROP_KINDS = 10;
const int CROP_SLOTS = 2;

#ifndef SCATTER_COMPUTE
// Grid cell of the layer (world units) and the rules' lengths in metres (LookPreset.vegetation()).
uniform float crop_cell;
uniform float crop_segment_m = 1.5;
uniform float crop_border_m = 1.0;
// The ring's sink / blend band (VegetationRing.uniform: from, to, noise, wavelength; metres).
uniform vec4 crop_ring = vec4(30.0, 60.0, 8.0, 40.0);
uniform float crop_jitter = 0.15;
uniform float crop_height_var = 0.1;
uniform float crop_track_m = 0.45;
uniform float crop_gauge_m = 1.8;
// Per FieldParcels.Kind (CropKind): row spacing (m), mesh (0 none, 1 strip, 2 short strip), plant
// height range (m), share of the segments that stand, tramline period (m).
uniform float crop_spacing[10];
uniform float crop_mesh[10];
uniform vec2 crop_height_m[10];
uniform float crop_keep[10];
uniform float crop_tram[10];
#endif

struct CropSegment {
	vec2 position; // metres, on its row with the jitter
	vec2 dir;
	vec2 normal;
	int kind;
	float height; // metres
	float lean;
	bool mirror;
	float tint;
	float phase;
	float pid;
};

// CropPlantRules.parcel_at: a crop interior at p (metres), its kind, the row normal and the
// parcel's id (0..1).
bool crop_parcel_at(vec2 p, out int kind, out vec2 normal, out float pid) {
	kind = 0;
	normal = vec2(1.0, 0.0);
	pid = 0.0;
	if (!use_parcels) {
		return false;
	}
	ivec2 q = ivec2(floor((p - parcel_origin_m) / parcel_metres_per_pixel));
	ivec2 size = textureSize(parcels, 0);
	if (q.x < 0 || q.y < 0 || q.x >= size.x || q.y >= size.y) {
		return false;
	}
	vec4 texel = texelFetch(parcels, q, 0);
	kind = int(round(texel.r * 255.0));
	if (kind == CROP_PARCEL_NONE || kind == CROP_PARCEL_MEADOW || kind == CROP_PARCEL_BALK) {
		return false;
	}
	bool real = texel.b > 0.0;
	int flag = real ? SHRUB_NO_REAL_PARCEL : SHRUB_NO_STRIP_PARCEL;
	ivec2 t = shrub_texel(p / metres_per_unit);
	int byte_value = t.x < 0 ? SHRUB_CODE_KEEP_OFF : int(round(texelFetch(habitat, t, 0).r * 255.0));
	if ((byte_value & flag) != 0) {
		return false;
	}
	int green = int(round(texel.g * 255.0));
	normal = (green & 1) == 1 ? vec2(0.0, 1.0) : vec2(1.0, 0.0);
	if (real) {
		// FieldParcels.code_angle
		float angle = (round(texel.b * 255.0) - 0.5) / 254.0 * PI;
		normal = vec2(-sin(angle), cos(angle));
	}
	pid = float(green >> 1) / 127.0;
	return true;
}

bool crop_is_crop(vec2 p) {
	int kind;
	vec2 normal;
	float pid;
	return crop_parcel_at(p, kind, normal, pid);
}

// CropPlantRules.row_phase
float crop_row_phase(int row) {
	return veg_unit(veg_cell_hash(shrub_seed, ivec2(row, 0), CROP_ROW_SALT), 0);
}

// CropPlantRules.in_track
bool crop_in_track(float row_across, float row_m, float tram_m) {
	if (tram_m <= 0.0) {
		return false;
	}
	float d = abs(mod(row_across + 0.5 * tram_m, tram_m) - 0.5 * tram_m);
	return abs(d - 0.5 * crop_gauge_m) < 0.5 * crop_track_m + CROP_TRACK_PAD * row_m;
}

// CropPlantRules.segment: the row segment of `cell`, false when it holds none. The caller has
// checked nothing: every cheap rejection is here, in the reference's order.
bool crop_segment(ivec2 cell, int slot, out CropSegment s) {
	s = CropSegment(vec2(0.0), vec2(1.0, 0.0), vec2(0.0, 1.0), 0, 0.0, 1.0, false, 0.0, 0.0, 0.0);
	vec2 q = (vec2(cell) + 0.5) * crop_cell * metres_per_unit;
	int kind;
	vec2 normal;
	float pid;
	if (!crop_parcel_at(q, kind, normal, pid) || crop_mesh[kind] < 0.5) {
		return false;
	}
	vec2 dir = vec2(normal.y, -normal.x);
	float row_m = crop_spacing[kind];
	float half_cell = 0.5 * crop_cell * metres_per_unit;
	float reach = half_cell * (abs(normal.x) + abs(normal.y));
	float w0 = dot(q, normal);
	float u0 = dot(q, dir);
	int k0 = int(ceil((w0 - reach) / row_m - 0.5));
	int k1 = int(floor((w0 + reach) / row_m - 0.5));
	int hits = 0;
	for (int dk = 0; dk < 8; dk++) {
		int k = k0 + dk;
		if (k > k1) {
			break;
		}
		float w = (float(k) + 0.5) * row_m;
		float phase = crop_row_phase(k);
		int m0 = int(ceil((u0 - reach) / crop_segment_m - 0.5 - phase));
		int m1 = int(floor((u0 + reach) / crop_segment_m - 0.5 - phase));
		for (int dm = 0; dm < 3; dm++) {
			int m = m0 + dm;
			if (m > m1) {
				break;
			}
			float u = (float(m) + 0.5 + phase) * crop_segment_m;
			vec2 at = dir * u + normal * w;
			if (at.x >= q.x - half_cell && at.x < q.x + half_cell && at.y >= q.y - half_cell && at.y < q.y + half_cell) {
				hits++;
				if (hits != slot + 1) {
					continue;
				}
				if (crop_in_track(w, row_m, crop_tram[kind])) {
					return false;
				}
				uint h = veg_cell_hash(shrub_seed, ivec2(k, m), CROP_SEGMENT_SALT);
				if (veg_unit(h, CROP_PART_KEEP) >= crop_keep[kind]) {
					return false;
				}
				float end = 0.5 * crop_segment_m + crop_border_m;
				if (!crop_is_crop(at + normal * crop_border_m) || !crop_is_crop(at - normal * crop_border_m)
						|| !crop_is_crop(at + dir * end) || !crop_is_crop(at - dir * end)) {
					return false;
				}
				float across = (veg_unit(h, CROP_PART_JITTER) - 0.5) * 2.0 * crop_jitter * row_m;
				// Off the buildings (TASK-195b): the segment's centre, world units.
				if (building_blocked((at + normal * across) / metres_per_unit)) {
					return false;
				}
				float variation = 1.0 + (veg_unit(h, CROP_PART_VARIATION) - 0.5) * 2.0 * crop_height_var;
				vec2 range = crop_height_m[kind];
				s.position = at + normal * across;
				s.dir = dir;
				s.normal = normal;
				s.kind = kind;
				s.height = mix(range.x, range.y, veg_unit(h, CROP_PART_HEIGHT)) * variation;
				s.lean = veg_unit(h, CROP_PART_LEAN) < 0.5 ? 1.0 : -1.0;
				s.mirror = veg_unit(h, CROP_PART_MIRROR) < 0.5;
				s.tint = veg_unit(h, CROP_PART_TINT);
				s.phase = veg_unit(h, CROP_PART_TINT + 1);
				s.pid = pid;
				return true;
			}
		}
	}
	return false;
}
