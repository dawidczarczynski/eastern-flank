// The trees of the towns (TASK-274c): the GLSL twin of TownTreeRules
// (src/presentation/town_tree_rules.gd), used by the town pass of area_tree_cells.glsl. Needs
// town_green.gdshaderinc and area_trees.gdshaderinc before it and the fields of
// TownTreeRules.FIELDS in the pass's block. tests/unit/test_town_trees.gd compares the constants
// and formulas. Change both together.

const uint TOWN_TREE_POINT_SALT = 31745u; // 0x7C01
const uint TOWN_TREE_VALUE_SALT = 31746u; // 0x7C02
const uint TOWN_TREE_CLUMP_SALT = 31747u; // 0x7C03
const float TOWN_TREE_JITTER = 0.8;
const int TOWN_TREE_PART_CHANCE = 0;
const int TOWN_TREE_PART_HEIGHT = 1;
const int TOWN_TREE_PART_WIDTH = 2;
const int TOWN_TREE_PART_SPECIES = 3;
const float TOWN_TREE_CLUMP_FROM = 0.5;
const float TOWN_TREE_WIDTH_MIN = 0.85;
const float TOWN_TREE_WIDTH_SPAN = 0.3;

// TownTreeRules.point
vec2 town_tree_point(ivec2 cell) {
	return veg_point(
		veg_cell_hash(town_seed, cell, TOWN_TREE_POINT_SALT), cell, town_tree_cell, TOWN_TREE_JITTER
	);
}

// TownTreeRules._hard
bool town_tree_hard_at(vec2 p) {
	int cell_class = town_class(town_cell(p));
	return cell_class >= 1 && cell_class < TOWN_SOFT_FIRST;
}

// TownTreeRules._between_hard
bool town_tree_between_hard(vec2 p) {
	if (town_tree_hard <= 0.0) {
		return false;
	}
	const vec2 ways[4] = vec2[](vec2(1.0, 0.0), vec2(0.0, 1.0), vec2(0.7, 0.7), vec2(0.7, -0.7));
	for (int k = 0; k < 4; k++) {
		vec2 step_to = ways[k] * town_tree_hard;
		if (town_tree_hard_at(p + step_to) && town_tree_hard_at(p - step_to)) {
			return true;
		}
	}
	return false;
}

// TownTreeRules._habitat_at
int town_tree_habitat(vec2 p, uint h) {
	ivec2 c = town_cell(p);
	if (c.x < 0) {
		return TOWN_NONE;
	}
	int cell_class = town_class(c);
	int found = town_habitat(c, cell_class);
	if (veg_unit(h, TOWN_TREE_PART_CHANCE) >= town_tree_chance[found]) {
		return TOWN_NONE;
	}
	if (town_keep(c) >= (found == TOWN_ESTATE ? TOWN_KEEP_ESTATE : TOWN_KEEP_TREES)) {
		return TOWN_NONE;
	}
	if (town_tree_clumps[found] != 0
			&& veg_value_noise(town_seed, p, town_clump_wave, TOWN_TREE_CLUMP_SALT) < TOWN_TREE_CLUMP_FROM) {
		return TOWN_NONE;
	}
	if (town_tree_between_hard(p)) {
		return TOWN_NONE;
	}
	if (cell_class == 0 && (area_texel_byte(p) == AREA_KEEP_OFF || area_is_forest(p))) {
		return TOWN_NONE;
	}
	return found;
}

// TownTreeRules.species_of
int town_tree_species(vec4 shares, float roll) {
	if (roll < shares.x) {
		return 2;
	}
	if (roll < shares.y) {
		return 3;
	}
	if (roll < shares.z) {
		return 4;
	}
	return roll < shares.w ? 1 : 0;
}

// TownGreenMap.by_field
bool town_by_field(vec2 p) {
	const vec2 steps[5] = vec2[](vec2(0.0), vec2(-1.0, 0.0), vec2(1.0, 0.0), vec2(0.0, -1.0), vec2(0.0, 1.0));
	for (int k = 0; k < 5; k++) {
		if (area_parcel_blocks(p + steps[k] * town_field_edge)) {
			return true;
		}
	}
	return false;
}

// TownTreeRules.cell_tree with the outputs of area_tree_at.
bool town_tree_at(
	ivec2 cell, vec2 p, out float ground, out int kind, out int species, out int variant,
	out float size, out float height, out float yaw, out vec4 custom
) {
	ground = 0.0;
	kind = AREA_OPEN;
	species = 0;
	variant = 0;
	size = 0.0;
	height = 0.0;
	yaw = 0.0;
	custom = vec4(0.0);
	if (p.x < mask_area.x || p.y < mask_area.y || p.x >= mask_area.z || p.y >= mask_area.w) {
		return false;
	}
	uint h = veg_cell_hash(town_seed, cell, TOWN_TREE_VALUE_SALT);
	int found = town_tree_habitat(p, h);
	if (found == TOWN_NONE || town_by_field(p) || building_blocked(p)) {
		return false;
	}
	ground = area_lattice(p);
	if (ground < AREA_MIN_GROUND) {
		return false;
	}
	species = town_tree_species(town_tree_shares[found], veg_unit(h, TOWN_TREE_PART_SPECIES));
	vec2 limits = town_tree_height[found];
	height = mix(limits.x, limits.y, veg_unit(h, TOWN_TREE_PART_HEIGHT)) / town_species_m[species];
	size = height * (TOWN_TREE_WIDTH_MIN + TOWN_TREE_WIDTH_SPAN * veg_unit(h, TOWN_TREE_PART_WIDTH));
	variant = min(int(veg_unit(h, AREA_PART_VARIANT) * float(AREA_VARIANTS)), AREA_VARIANTS - 1);
	yaw = veg_unit(h, AREA_PART_YAW) * 6.2831853;
	custom = vec4(
		(veg_unit(h, AREA_PART_HUE) * 2.0 - 1.0) * AREA_HUE_SHIFT,
		mix(AREA_VALUE_MIN, AREA_VALUE_MAX, veg_unit(h, AREA_PART_VALUE)),
		mix(AREA_SATURATION_MIN, AREA_SATURATION_MAX, veg_unit(h, AREA_PART_SATURATION)),
		veg_unit(h, AREA_PART_PHASE)
	);
	return true;
}
