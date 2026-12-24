// Where the plants of the towns may grow (TASK-274c): the GLSL twin of TownGreenMap
// (src/presentation/town_green_map.gd) and TownGreenRules.habitat, for the compute passes. The pass
// declares town_on, town_origin, town_per_unit, town_habitat_by_zone[27], town_habitat_by_place[7],
// town_open_by_zone[9], town_field_edge (TownGreenMap.BLOCK_FIELDS) and the samplers town_classes, town_zones,
// town_places, town_keep_map, town_houses.
// tests/unit/test_town_green.gd compares the constants. Change both together.

const int TOWN_SOFT_FIRST = 5;
const int TOWN_SOFT_COUNT = 3;
const int TOWN_CELLS_PER_ZONE = 8;
// TownGreenRules.Habitat
const int TOWN_NONE = 0;
const int TOWN_ESTATE = 1;
const int TOWN_PARK = 2;
const int TOWN_GARDEN = 3;
const int TOWN_WASTE = 4;
const int TOWN_ROUGH = 5;
// TownGreenRules.Keep
const int TOWN_KEEP_ESTATE = 1;
const int TOWN_KEEP_TREES = 2;
const int TOWN_KEEP_PLANTS = 3;
const int TOWN_KEEP_PAVED = 4;
// TownGreenMap
const int TOWN_NEAR_HOUSE = 1;
const int TOWN_BY_HOUSE = 2;

int town_byte(float value) {
	return int(round(value * 255.0));
}

// TownGreenMap.cell_of: (-1, -1) outside or without town ground.
ivec2 town_cell(vec2 p) {
	if (!town_on) {
		return ivec2(-1);
	}
	ivec2 c = ivec2(floor((p - town_origin) * town_per_unit));
	ivec2 cells = textureSize(town_classes, 0);
	return c.x < 0 || c.y < 0 || c.x >= cells.x || c.y >= cells.y ? ivec2(-1) : c;
}

// The ground class (TownGroundRules.Ground) of a cell; 0 outside.
int town_class(ivec2 c) {
	return c.x < 0 ? 0 : town_byte(texelFetch(town_classes, c, 0).r);
}

// TownGreenMap.house
int town_house(ivec2 c) {
	return town_byte(texelFetch(town_houses, c, 0).r);
}

int town_zone(ivec2 c) {
	return town_byte(texelFetch(town_zones, c / TOWN_CELLS_PER_ZONE, 0).r);
}

// TownGreenMap.takes of a cell whose class is known.
bool town_takes(ivec2 c, int cell_class) {
	return cell_class != 0 && town_open_by_zone[town_zone(c)] == 0;
}

// TownGreenMap.habitat of a cell whose class is known.
int town_habitat(ivec2 c, int cell_class) {
	if (c.x < 0) {
		return TOWN_NONE;
	}
	int soft = cell_class - TOWN_SOFT_FIRST;
	if (cell_class != 0 && (soft < 0 || soft >= TOWN_SOFT_COUNT)) {
		return TOWN_NONE;
	}
	int found = town_habitat_by_place[town_byte(texelFetch(town_places, c, 0).r)];
	if (found < 0) {
		found = cell_class == 0 ? TOWN_NONE : town_habitat_by_zone[town_zone(c) * TOWN_SOFT_COUNT + soft];
	}
	return found == TOWN_GARDEN && town_house(c) == 0 ? TOWN_NONE : found;
}

// TownGreenMap.keep
int town_keep(ivec2 c) {
	return town_byte(texelFetch(town_keep_map, c, 0).r);
}
