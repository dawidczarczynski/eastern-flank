// The items of the town places (TASK-274c): the GLSL twin of TownPlaces.item
// (src/presentation/town_places.gd) and TownHerbs.cell_herb (src/presentation/town_herbs.gd), for
// town_places_cells.glsl, which declares the block (TownPlacesField.BLOCK_FIELDS) and the samplers.
// tests/unit/test_town_places.gd compares the constants. Change both together.

// TownPlaces.Kind
const int PLACE_STONE = 0;
const int PLACE_HEDGE = 1;
const int PLACE_SHED = 2;
const int PLACE_PROP = 3;
const int PLACE_FLOWER = 4;
const uint PLACE_ITEM_SALT = 32257u; // 0x7E01
const int PLACE_PART_STANDS = 0;
const int PLACE_PART_MODEL = 1;
const int PLACE_PART_TINT = 2;
const int PLACE_PART_COLOUR = 3;
const int PLACE_PART_WIDE = 4;
const int PLACE_PART_TALL = 5;
const int PLACE_PART_ALONG = 6;
const int PLACE_PART_ACROSS = 7;
// TownHerbs
const uint LAWN_POINT_SALT = 32517u; // 0x7F05
const uint LAWN_VALUE_SALT = 32518u; // 0x7F06
const uint LAWN_BARE_SALT = 32519u; // 0x7F07
const float LAWN_JITTER = 0.95;
const float LAWN_BARE_M = 3.0;
const float LAWN_BARE_KEEP = 0.45;
const uint HERB_POINT_SALT = 32513u; // 0x7F01
const uint HERB_VALUE_SALT = 32514u; // 0x7F02
const uint HERB_PATCH_SALT = 32515u; // 0x7F03
const uint HERB_KIND_SALT = 32516u; // 0x7F04
const float HERB_JITTER = 0.9;
const float HERB_PATCH_FROM = 0.3;
const float HERB_PATCH_FULL = 0.7;
const float HERB_KIND_WAVES = 2.5;
const float PLACE_TAU = 6.283185307179586;

vec4 place_texel(int n) {
	return texelFetch(place_pieces_map, ivec2(n % 1024, n / 1024), 0);
}

// TownPlaces._grave_ground
bool place_grave_ground(vec2 p) {
	ivec2 c = town_cell(p);
	if (c.x < 0) {
		return true;
	}
	int ground = town_class(c);
	return (ground == 0 || (ground >= TOWN_SOFT_FIRST && ground < 8)) && town_keep(c) < TOWN_KEEP_PLANTS;
}

// TownPlaces.item of a piece whose head and bounds are known: false without an item. `size` metres
// per model unit, `lift` metres above the ground.
bool place_item(
	int piece, int slot, vec4 head, vec4 around, out vec2 p, out float yaw, out vec4 custom,
	out vec3 size, out float lift
) {
	int kind = int(head.z);
	int first = int(head.x);
	uint h = veg_cell_hash(place_seed, ivec2(slot, piece), PLACE_ITEM_SALT);
	custom = vec4(0.0, mix(0.8, 1.15, veg_unit(h, PLACE_PART_TINT)), veg_unit(h, PLACE_PART_COLOUR), 0.0);
	size = vec3(1.0);
	lift = 0.0;
	yaw = 0.0;
	p = vec2(0.0);
	if (kind == PLACE_STONE || kind == PLACE_HEDGE) {
		vec4 at = scatter_polyline_at(first, int(head.y), (float(slot) + 0.5) * around.w);
		p = at.xy;
		yaw = atan(-at.w, at.z);
		if (kind == PLACE_STONE) {
			int start = int(scatter_line_vertex(first).w);
			if ((start + slot) % (grave_lap.x + grave_lap.y) >= grave_lap.x) {
				return false;
			}
			if (veg_unit(h, PLACE_PART_STANDS) >= grave_share || !place_grave_ground(p)) {
				return false;
			}
			custom.r = veg_unit(h, PLACE_PART_MODEL) < grave_cross_share ? 1.0 : 0.0;
			size = vec3(
				mix(0.85, 1.1, veg_unit(h, PLACE_PART_WIDE)), mix(0.75, 1.2, veg_unit(h, PLACE_PART_TALL)), 1.0
			);
		} else {
			size = vec3(around.w * metres_per_unit, hedge_size.y, hedge_size.x);
		}
	} else if (kind == PLACE_FLOWER) {
		vec4 bed = scatter_line_vertex(first);
		vec2 room = bed_size * 0.86;
		if (bed.w > 0.5) {
			room = planter_size.xy * 0.8;
			lift = planter_size.z;
		}
		float across = veg_unit(h, PLACE_PART_ACROSS);
		vec2 at = vec2(veg_unit(h, PLACE_PART_ALONG) - 0.5, across - 0.5) * room / metres_per_unit;
		float c = cos(bed.z);
		float s = sin(bed.z);
		p = bed.xy + vec2(at.x * c + at.y * s, -at.x * s + at.y * c);
		yaw = veg_unit(h, PLACE_PART_MODEL) * PLACE_TAU;
		uint of_bed = veg_cell_hash(place_seed, ivec2(-1, piece), PLACE_ITEM_SALT);
		custom.r = 2.0 + float((int(veg_unit(of_bed, PLACE_PART_MODEL) * 3.0) + int(floor(across * 2.0))) % 3);
		float tall = mix(flower_height.x, flower_height.y, veg_unit(h, PLACE_PART_TALL));
		size = vec3(tall * 1.2, tall, tall * 1.2);
	} else {
		vec4 at = scatter_line_vertex(first + slot);
		p = at.xy;
		yaw = at.z;
		custom.r = at.w;
	}
	return true;
}

// TownLawn.cell_tuft: `rough` 0 lawn, 1 rough grass; `tall` metres.
bool lawn_at(ivec2 cell, vec2 p, out float rough, out float tall, out float yaw, out float tint) {
	rough = 0.0;
	tall = 0.0;
	yaw = 0.0;
	tint = 1.0;
	ivec2 c = town_cell(p);
	int ground = town_class(c);
	if ((ground != 5 && ground != 6) || town_keep(c) >= TOWN_KEEP_PLANTS) {
		return false;
	}
	uint h = veg_cell_hash(place_seed, cell, LAWN_VALUE_SALT);
	float bare = veg_value_noise(place_seed, p, LAWN_BARE_M / metres_per_unit, LAWN_BARE_SALT);
	if (veg_unit(h, 0) >= lawn_chance * mix(LAWN_BARE_KEEP, 1.0, bare)) {
		return false;
	}
	if (worn_inside(p * metres_per_unit) > 0.0) {
		return false;
	}
	rough = ground == 6 ? 1.0 : 0.0;
	vec2 limits = ground == 6 ? lawn_heights.zw : lawn_heights.xy;
	tall = mix(limits.x, limits.y, veg_unit(h, 1));
	yaw = veg_unit(h, 2) * PLACE_TAU;
	tint = mix(0.8, 1.2, veg_unit(h, 3));
	return true;
}

// TownHerbs.cell_herb: kind 0 goldenrod, 1 weed; `tall` metres.
bool herb_at(ivec2 cell, vec2 p, out int kind, out float tall, out float yaw, out float tint) {
	kind = 0;
	tall = 0.0;
	yaw = 0.0;
	tint = 1.0;
	ivec2 c = town_cell(p);
	int ground = town_class(c);
	if (ground != 6 && ground != 7) {
		return false;
	}
	uint h = veg_cell_hash(place_seed, cell, HERB_VALUE_SALT);
	float chance = herb_chance[town_habitat(c, ground)];
	if (chance <= 0.0) {
		return false;
	}
	if (town_keep(c) >= TOWN_KEEP_PLANTS) {
		return false;
	}
	float patch_noise = veg_value_noise(place_seed, p, herb_patch, HERB_PATCH_SALT);
	if (veg_unit(h, 0) >= chance * smoothstep(HERB_PATCH_FROM, HERB_PATCH_FULL, patch_noise)) {
		return false;
	}
	kind = veg_value_noise(place_seed, p, herb_patch * HERB_KIND_WAVES, HERB_KIND_SALT) < herb_goldenrod ? 0 : 1;
	vec2 limits = kind == 0 ? herb_heights.xy : herb_heights.zw;
	tall = mix(limits.x, limits.y, veg_unit(h, 1));
	yaw = veg_unit(h, 2) * PLACE_TAU;
	tint = mix(0.8, 1.15, veg_unit(h, 3));
	return true;
}
