// The crops' mid band (TASK-251): the GLSL twin of CropFarRules (src/presentation/crop_far_rules.gd,
// the reference the tests use; tests/unit/test_crop_far_rules.gd checks the constants below).
// One coarse card group per cell of a 2 m grid on a standing crop, on the near plants' rows, that
// grows in over the near ring's band (1 - veg_ring_height: near + band = 1) and sinks / blends into
// the terrain colour at the band's far end. Included after crop_plant_rules.gdshaderinc and
// vegetation_ring.gdshaderinc by the compute pass (crop_far_cells.glsl, SCATTER_COMPUTE: the
// uniforms below are members of its storage block, CropFarBand.FAR_FIELDS) and the draw shader
// (crop_far.gdshader). Change both together.

const uint CROP_FAR_SALT = 23555u; // 0x5C03
const int CROP_FAR_PART_KEEP = 0;
const int CROP_FAR_PART_HEIGHT = 3;
const int CROP_FAR_PART_VARIATION = 4;
const int CROP_FAR_PART_LEAN = 5;
const int CROP_FAR_PART_MIRROR = 6;
const int CROP_FAR_PART_TINT = 7;
const int CROP_FAR_PART_PHASE = 8;
// CropKind.PlantMesh.STRIP: the standing kinds.
const float CROP_FAR_STANDING = 1.0;

#ifndef SCATTER_COMPUTE
// The band's grid cell (world units).
uniform float crop_far_cell;
// CropFarRules.uniform: reach (m), end_from (share of the reach), height_k, density.
uniform vec4 crop_far = vec4(250.0, 0.8, 1.15, 1.0);
// CropFarRules.card_uniform: the card's length along its row and its canopy width (m).
uniform vec2 crop_far_card = vec2(2.6, 2.2);
#endif

// CropFarRules.band_factor
float crop_far_band(float distance_m, vec2 p_m) {
	return 1.0 - veg_ring_height(shrub_seed, distance_m, p_m, crop_ring);
}

// CropFarRules.end_factor
float crop_far_end(float distance_m) {
	return 1.0 - smoothstep(crop_far.y * crop_far.x, crop_far.x, distance_m);
}

// CropFarRules.height_factor
float crop_far_height(float distance_m, vec2 p_m) {
	return crop_far_band(distance_m, p_m) * crop_far_end(distance_m);
}

// CropFarRules.blend
float crop_far_blend(float distance_m, vec2 p_m) {
	return max(1.0 - crop_far_band(distance_m, p_m), 1.0 - crop_far_end(distance_m));
}

// CropFarRules.row_of
int crop_far_row(float across, float row_m) {
	return int(floor(across / row_m));
}

// CropFarRules.card: the card of `cell` (its height before the band's factors), false when the cell
// carries none.
bool crop_far_card_at(ivec2 cell, out CropSegment s) {
	s = CropSegment(vec2(0.0), vec2(1.0, 0.0), vec2(0.0, 1.0), 0, 0.0, 1.0, false, 0.0, 0.0, 0.0);
	vec2 q = (vec2(cell) + 0.5) * crop_far_cell * metres_per_unit;
	int kind;
	vec2 normal;
	float pid;
	if (!crop_parcel_at(q, kind, normal, pid) || abs(crop_mesh[kind] - CROP_FAR_STANDING) > 0.5) {
		return false;
	}
	uint h = veg_cell_hash(shrub_seed, cell, CROP_FAR_SALT);
	if (veg_unit(h, CROP_FAR_PART_KEEP) >= crop_far.w) {
		return false;
	}
	vec2 dir = vec2(normal.y, -normal.x);
	float row_m = crop_spacing[kind];
	int row = crop_far_row(dot(q, normal), row_m);
	vec2 at = dir * dot(q, dir) + normal * ((float(row) + 0.5) * row_m);
	vec2 half_size = 0.5 * crop_far_card;
	if (!crop_is_crop(at + normal * half_size.y) || !crop_is_crop(at - normal * half_size.y)
			|| !crop_is_crop(at + dir * half_size.x) || !crop_is_crop(at - dir * half_size.x)) {
		return false;
	}
	// Off the buildings (TASK-195b): the card's centre, world units.
	if (building_blocked(at / metres_per_unit)) {
		return false;
	}
	float variation = 1.0 + (veg_unit(h, CROP_FAR_PART_VARIATION) - 0.5) * 2.0 * crop_height_var;
	vec2 range = crop_height_m[kind];
	s.position = at;
	s.dir = dir;
	s.normal = normal;
	s.kind = kind;
	s.height = mix(range.x, range.y, veg_unit(h, CROP_FAR_PART_HEIGHT)) * variation * crop_far.z;
	s.lean = veg_unit(h, CROP_FAR_PART_LEAN) < 0.5 ? 1.0 : -1.0;
	s.mirror = veg_unit(h, CROP_FAR_PART_MIRROR) < 0.5;
	s.tint = veg_unit(h, CROP_FAR_PART_TINT);
	s.phase = veg_unit(h, CROP_FAR_PART_PHASE);
	s.pid = pid;
	return true;
}
