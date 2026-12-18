// The scattered trees of the real-scale countryside (TASK-275k): the GLSL twin of AreaTreeRules
// (src/presentation/area_tree_rules.gd, the reference the tests use), used by the compute pass of
// AreaTreeField (area_tree_cells.glsl: the full trees go to the forest's lists, the impostors to
// the field's own list). A tree is a pure function of its grid cell (vegetation_hash.gdshaderinc)
// and the map textures the shrubs read: the habitat codes and the blurred forest stand
// (VegetationMasks), the parcels (ParcelMap), the drawn lattice heights.
// tests/unit/test_area_trees.gd checks the constants below against the GDScript ones and that
// the formulas are the reference's. Change both together. The compute pass declares the uniforms
// (members of its block: area_seed, area_spacing, area_shares, mask_area, mask_per_unit,
// use_parcels, parcel_origin_m, parcel_metres_per_pixel, metres_per_unit, height_origin,
// height_step, height_cells, water_surface; samplers habitat, forest_edge, parcels, heights) and
// includes vegetation_hash and building_mask before this file.

const uint AREA_POINT_SALT = 31489u; // 0x7B01
const uint AREA_VALUE_SALT = 31490u; // 0x7B02
const int AREA_PART_ROLE = 0;
const int AREA_PART_KEEP = 1;
const int AREA_PART_SIZE = 2;
const int AREA_PART_HEIGHT = 3;
const int AREA_PART_CONIFER = 4;
const int AREA_PART_SPECIES = 5;
const int AREA_PART_VARIANT = 6;
const int AREA_PART_YAW = 7;
const int AREA_PART_HUE = 8;
const int AREA_PART_VALUE = 9;
const int AREA_PART_SATURATION = 10;
const int AREA_PART_PHASE = 11;
const int AREA_PART_AUTUMN = 12;
const int AREA_PART_AUTUMN_HUE = 13;
const float AREA_JITTER = 0.8;
const float AREA_TREE_SHARE = 0.5555556;
const float AREA_OPEN_KEEP = 0.0666667;
const float AREA_EDGE_TREE_SHARE = 0.25;
const float AREA_CLEARING_RADIUS = 0.3;
const float AREA_EDGE_REACH = 0.12;
const int AREA_FOREST_FROM = 128;
const int AREA_KEEP_OFF = 255;
const int AREA_PARCEL_NONE = 0;
const int AREA_PARCEL_BALK = 8;
// VegetationMasks parcel flags.
const int AREA_NO_REAL_PARCEL = 128;
const int AREA_NO_STRIP_PARCEL = 64;
const float AREA_MIN_GROUND = 0.05;
const float AREA_HIGH_GROUND = 0.6;
const float AREA_CONIFER_HIGH = 0.8;
const float AREA_CONIFER_LOW = 0.35;
const float AREA_TREE_SCALE_MIN = 0.7;
const float AREA_TREE_SCALE_SPAN = 0.6;
const float AREA_YOUNG_SCALE_MIN = 0.4;
const float AREA_YOUNG_SCALE_SPAN = 0.2;
const float AREA_HEIGHT_MIN = 0.9;
const float AREA_HEIGHT_SPAN = 0.3;
// TreeSpecies: hue shift, value and saturation factors, the odd yellower deciduous tree.
const float AREA_HUE_SHIFT = 0.03;
const float AREA_VALUE_MIN = 0.85;
const float AREA_VALUE_MAX = 1.1;
const float AREA_SATURATION_MIN = 0.9;
const float AREA_SATURATION_MAX = 1.05;
const float AREA_AUTUMN_HUE_MIN = 0.04;
const float AREA_AUTUMN_HUE_MAX = 0.07;
const int AREA_VARIANTS = 3;
// AreaTreeRules.Kind
const int AREA_NONE = 0;
const int AREA_FOREST = 1;
const int AREA_OPEN = 2;
const int AREA_YOUNG = 3;
// Hex.SQRT3
const float AREA_SQRT3 = 1.7320508;

// AreaTreeRules.point
vec2 area_point(ivec2 cell) {
	return veg_point(veg_cell_hash(area_seed, cell, AREA_POINT_SALT), cell, area_spacing, AREA_JITTER);
}

// TerrainLattice.mesh_height_at
float area_lattice(vec2 p) {
	float fx = clamp((p.x - height_origin.x) / height_step, 0.0, float(height_cells.x));
	float fz = clamp((p.y - height_origin.y) / height_step, 0.0, float(height_cells.y));
	int i = min(int(floor(fx)), height_cells.x - 1);
	int j = min(int(floor(fz)), height_cells.y - 1);
	float u = fx - float(i);
	float v = fz - float(j);
	float ha = texelFetch(heights, ivec2(i, j), 0).r;
	float hb = texelFetch(heights, ivec2(i + 1, j), 0).r;
	float hc = texelFetch(heights, ivec2(i, j + 1), 0).r;
	float h;
	if (u + v <= 1.0) {
		h = ha + u * (hb - ha) + v * (hc - ha);
	} else {
		float hd = texelFetch(heights, ivec2(i + 1, j + 1), 0).r;
		h = hd + (1.0 - u) * (hc - hd) + (1.0 - v) * (hb - hd);
	}
	return max(h, water_surface);
}

// VegetationMasks.texel: (-1, -1) outside the masks.
ivec2 area_texel(vec2 p) {
	ivec2 t = ivec2(floor((p - mask_area.xy) * mask_per_unit));
	ivec2 size = textureSize(habitat, 0);
	if (t.x < 0 || t.y < 0 || t.x >= size.x || t.y >= size.y) {
		return ivec2(-1);
	}
	return t;
}

// VegetationMasks.texel_byte (KEEP_OFF outside the masks).
int area_texel_byte(vec2 p) {
	ivec2 t = area_texel(p);
	return t.x < 0 ? AREA_KEEP_OFF : int(round(texelFetch(habitat, t, 0).r * 255.0));
}

// AreaTreeRules.is_forest
bool area_is_forest(vec2 p) {
	ivec2 t = area_texel(p);
	return t.x >= 0 && int(round(texelFetch(forest_edge, t, 0).r * 255.0)) >= AREA_FOREST_FROM;
}

// AreaTreeRules._beyond_is_stand
bool area_beyond_is_stand(vec2 p) {
	return area_is_forest(p) || area_texel_byte(p) == AREA_KEEP_OFF;
}

// AreaTreeRules.hex_centre_distance (Hex.from_world, size 1)
float area_hex_centre_distance(vec2 p) {
	float qf = AREA_SQRT3 / 3.0 * p.x - p.y / 3.0;
	float rf = 2.0 / 3.0 * p.y;
	float sf = -qf - rf;
	float q = round(qf);
	float r = round(rf);
	float s = round(sf);
	float dq = abs(q - qf);
	float dr = abs(r - rf);
	float ds = abs(s - sf);
	if (dq > dr && dq > ds) {
		q = -r - s;
	} else if (dr > ds) {
		r = -q - s;
	}
	vec2 centre = vec2(AREA_SQRT3 * (q + r / 2.0), 1.5 * r);
	return distance(p, centre);
}

// AreaTreeRules.parcel_blocks
bool area_parcel_blocks(vec2 p) {
	if (!use_parcels) {
		return false;
	}
	ivec2 q = ivec2(floor((p * metres_per_unit - parcel_origin_m) / parcel_metres_per_pixel));
	ivec2 parcel_size = textureSize(parcels, 0);
	if (q.x < 0 || q.y < 0 || q.x >= parcel_size.x || q.y >= parcel_size.y) {
		return false;
	}
	vec4 texel = texelFetch(parcels, q, 0);
	int kind = int(round(texel.r * 255.0));
	if (kind == AREA_PARCEL_NONE || kind == AREA_PARCEL_BALK) {
		return false;
	}
	int flag = texel.b > 0.0 ? AREA_NO_REAL_PARCEL : AREA_NO_STRIP_PARCEL;
	return (area_texel_byte(p) & flag) == 0;
}

// AreaTreeRules.kind_at
int area_kind(ivec2 cell, vec2 p) {
	if (p.x < mask_area.x || p.y < mask_area.y || p.x >= mask_area.z || p.y >= mask_area.w) {
		return AREA_NONE;
	}
	if (area_texel_byte(p) == AREA_KEEP_OFF) {
		return AREA_NONE;
	}
	uint h = veg_cell_hash(area_seed, cell, AREA_VALUE_SALT);
	bool forest = area_is_forest(p);
	if (veg_unit(h, AREA_PART_ROLE) < AREA_TREE_SHARE) {
		if (area_hex_centre_distance(p) < AREA_CLEARING_RADIUS) {
			return AREA_NONE;
		}
		if (forest) {
			return AREA_FOREST;
		}
		return veg_unit(h, AREA_PART_KEEP) < AREA_OPEN_KEEP ? AREA_OPEN : AREA_NONE;
	}
	if (!forest || veg_unit(h, AREA_PART_KEEP) >= AREA_EDGE_TREE_SHARE) {
		return AREA_NONE;
	}
	float r = AREA_EDGE_REACH;
	if (area_beyond_is_stand(p + vec2(r, 0.0)) && area_beyond_is_stand(p - vec2(r, 0.0))
			&& area_beyond_is_stand(p + vec2(0.0, r)) && area_beyond_is_stand(p - vec2(0.0, r))) {
		return AREA_NONE;
	}
	return AREA_YOUNG;
}

// AreaTreeRules.cell_tree for a cell whose point `p` is known: false when the cell holds none.
// `ground` is the lattice height; the kind, species (TreeSpecies.all() index), variant, the
// tree's scale and height scale, yaw and the forest's INSTANCE_CUSTOM (hue, value, saturation,
// phase).
bool area_tree_at(
	ivec2 cell, vec2 p, out float ground, out int kind, out int species, out int variant,
	out float size, out float height, out float yaw, out vec4 custom
) {
	ground = 0.0;
	species = 0;
	variant = 0;
	size = 0.0;
	height = 0.0;
	yaw = 0.0;
	custom = vec4(0.0);
	kind = area_kind(cell, p);
	if (kind == AREA_NONE || area_parcel_blocks(p) || building_blocked(p)) {
		return false;
	}
	ground = area_lattice(p);
	if (ground < AREA_MIN_GROUND) {
		return false;
	}
	uint h = veg_cell_hash(area_seed, cell, AREA_VALUE_SALT);
	float conifer_chance = ground > AREA_HIGH_GROUND ? AREA_CONIFER_HIGH : AREA_CONIFER_LOW;
	bool conifer = veg_unit(h, AREA_PART_CONIFER) < conifer_chance;
	float roll = veg_unit(h, AREA_PART_SPECIES);
	if (conifer) {
		species = roll < area_shares.x ? 0 : 1;
	} else {
		species = roll < area_shares.y ? 2 : (roll < area_shares.z ? 3 : 4);
	}
	variant = min(int(veg_unit(h, AREA_PART_VARIANT) * float(AREA_VARIANTS)), AREA_VARIANTS - 1);
	bool young = kind == AREA_YOUNG;
	size = (young ? AREA_YOUNG_SCALE_MIN : AREA_TREE_SCALE_MIN)
		+ (young ? AREA_YOUNG_SCALE_SPAN : AREA_TREE_SCALE_SPAN) * veg_unit(h, AREA_PART_SIZE);
	height = size * (AREA_HEIGHT_MIN + AREA_HEIGHT_SPAN * veg_unit(h, AREA_PART_HEIGHT));
	yaw = veg_unit(h, AREA_PART_YAW) * 6.2831853;
	float hue = (veg_unit(h, AREA_PART_HUE) * 2.0 - 1.0) * AREA_HUE_SHIFT;
	if (!conifer && veg_unit(h, AREA_PART_AUTUMN) < area_shares.w) {
		hue = mix(AREA_AUTUMN_HUE_MIN, AREA_AUTUMN_HUE_MAX, veg_unit(h, AREA_PART_AUTUMN_HUE));
	}
	custom = vec4(
		hue,
		mix(AREA_VALUE_MIN, AREA_VALUE_MAX, veg_unit(h, AREA_PART_VALUE)),
		mix(AREA_SATURATION_MIN, AREA_SATURATION_MAX, veg_unit(h, AREA_PART_SATURATION)),
		veg_unit(h, AREA_PART_PHASE)
	);
	return true;
}
