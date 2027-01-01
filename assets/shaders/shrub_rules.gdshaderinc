// Where the shrubs of the real-scale countryside grow (TASK-217a, ADR 0033): the GLSL twin of
// ShrubRules (src/presentation/shrub_rules.gd, the reference the tests use), shared by
// shrub_impostor.gdshader and shrub_mesh.gdshader. A shrub is a pure function of its grid cell
// (vegetation_hash.gdshaderinc) and the map textures ShrubRules.bind / ShrubField bind once per
// map: the habitat codes and the blurred forest stand (VegetationMasks), the parcels (ParcelMap),
// the drawn lattice heights. tests/unit/test_shrub_rules.gd checks the constants below against
// the GDScript ones; the tables are uniforms. Change both together.

// A compute pass (.glsl: Godot does not resolve nested includes there) includes it itself.
#ifndef SCATTER_COMPUTE
#include "res://assets/shaders/vegetation_hash.gdshaderinc"
#include "res://assets/shaders/building_mask.gdshaderinc"
#endif

const uint SHRUB_POINT_SALT = 23297u; // 0x5B01
const uint SHRUB_VALUE_SALT = 23298u; // 0x5B02
const uint SHRUB_NOISE_SALT = 23299u; // 0x5B03
const uint SHRUB_VARIANT_SALT = 23300u; // 0x5B04
const uint SHRUB_CLUMP_SALT = 23301u; // 0x5B05
const float SHRUB_CLUMP_WAVELENGTH_SHARE = 0.25;
const float SHRUB_CLUMP_FROM = 0.45;
const float SHRUB_CLUMP_TO = 0.65;
const float SHRUB_CLUMP_DENSITY = 2.4;
const float SHRUB_CLUMP_SIZE_MIN = 0.5;
const float SHRUB_CLUMP_SIZE_MAX = 1.5;
const float SHRUB_HEIGHT_SKEW = 1.7;
const float SHRUB_WIDTH_MIN = 0.7;
const float SHRUB_WIDTH_SPAN = 0.6;
const int SHRUB_PART_CHANCE = 0;
const int SHRUB_PART_KIND = 1;
const int SHRUB_PART_HEIGHT = 2;
const int SHRUB_PART_WIDTH = 3;
const int SHRUB_PART_YAW = 4;
const int SHRUB_PART_HUE = 5;
const int SHRUB_PART_VALUE = 6;
const int SHRUB_PART_PHASE = 7;
const int SHRUB_PART_SPECK = 8;
// ShrubRules.PART_COVER / COVER_HEIGHT_M (TASK-275k: the ground cover).
const int SHRUB_PART_COVER = 9;
const float SHRUB_COVER_HEIGHT_MIN_M = 0.5;
const float SHRUB_COVER_HEIGHT_MAX_M = 1.2;
const float SHRUB_JITTER = 0.8;
const int SHRUB_EDGE_FROM = 8;
const int SHRUB_EDGE_TO = 247;
// ShrubRules.FRONT_BELOW / FRONT_BOOST / UNDER_SHARE (TASK-253c)
const int SHRUB_FRONT_BELOW = 128;
const float SHRUB_FRONT_BOOST = 1.8;
const float SHRUB_UNDER_SHARE = 0.6;
const int SHRUB_PARCEL_NONE = 0;
const int SHRUB_PARCEL_MEADOW = 7;
const int SHRUB_PARCEL_BALK = 8;
const int SHRUB_CROP_NONE = 0;
const int SHRUB_CROP_FIELD = 1;
const int SHRUB_CROP_BALK = 2;
// VegetationMasks parcel flags and code mask.
const int SHRUB_NO_REAL_PARCEL = 128;
const int SHRUB_NO_STRIP_PARCEL = 64;
const int SHRUB_CODE_MASK = 63;
const float SHRUB_HEATH_NOISE_MIN = 0.2;
const float SHRUB_HEATH_NOISE_SPAN = 1.6;
const float SHRUB_MEADOW_NOISE_FROM = 0.55;
const float SHRUB_MEADOW_NOISE_TO = 0.85;
const float SHRUB_HUE_SHIFT = 0.03;
const float SHRUB_VALUE_MIN = 0.85;
const float SHRUB_VALUE_MAX = 1.1;
const int SHRUB_VARIANTS = 3;
// VegetationMasks.Habitat codes.
const int SHRUB_CODE_FIELD_EDGE = 1;
const int SHRUB_CODE_HEATH = 2;
const int SHRUB_CODE_BANK = 3;
const int SHRUB_CODE_HEDGE = 4;
const int SHRUB_CODE_RIPARIAN_OUTER = 5;
const int SHRUB_CODE_RIPARIAN_MID = 6;
const int SHRUB_CODE_RIPARIAN_NEAR = 7;
const int SHRUB_CODE_KEEP_OFF = 255;
// ShrubRules.Habitat
const int SHRUB_NONE = 0;
const int SHRUB_FOREST_EDGE = 1;
const int SHRUB_HEDGE = 2;
const int SHRUB_BANK = 3;
const int SHRUB_HEATH = 4;
const int SHRUB_FIELD_EDGE = 5;
const int SHRUB_MEADOW = 6;
const int SHRUB_RIPARIAN_OUTER = 7;
const int SHRUB_RIPARIAN_MID = 8;
const int SHRUB_RIPARIAN_NEAR = 9;
const int SHRUB_RIPARIAN_CARR = 10;
const int SHRUB_FOREST_FLOOR = 11;
// ShoreField (TASK-223k): the depth code range and the carr rule.
const float SHORE_DEPTH_RANGE_M = 4.0;
const float SHORE_CARR_ABOVE_M = 2.5;
const float SHORE_CARR_MAX_SLOPE = 0.0875;

// Every uniform below is set by ShrubRules.bind / VegetationMasks.bind / ShrubField. A compute pass
// (SCATTER_COMPUTE, e.g. shrub_cells.glsl) declares the same names itself: the values in a storage
// block (ShrubField.RULES_BLOCK) and the textures as samplers.
#ifndef SCATTER_COMPUTE
uniform uint shrub_seed;
uniform float spacing;
uniform float noise_wavelength;
uniform float parcel_strip;
uniform float near_chunk;
uniform float min_ground;
uniform float metres_per_unit;
// The ground cover's chance per cell on the forest (x) and on open land (y) (TASK-275k).
uniform vec2 cover_chance;
uniform float habitat_chance[11];
uniform vec4 kind_shares[11];
// The shares of the alder and the tall willow per habitat (ShrubRules.TREE_SHARES).
uniform vec2 tree_shares[11];
// Height range (world units) and crown width over height per kind; linear leaf colour per kind.
uniform vec2 kind_heights[6];
uniform float kind_width_share[6];
uniform vec3 kind_colors[6];
uniform sampler2D habitat : filter_nearest, repeat_disable;
uniform sampler2D forest_edge : filter_nearest, repeat_disable;
// The masks' area (x0, z0, x1, z1) and texels per unit.
uniform vec4 mask_area;
uniform float mask_per_unit;
uniform bool use_parcels;
uniform sampler2D parcels : filter_nearest, repeat_disable;
uniform vec2 parcel_origin_m;
uniform float parcel_metres_per_pixel;
// The lattice: heights of (height_cells + 1)^2 vertices from height_origin, height_step apart.
uniform sampler2D heights : filter_nearest, repeat_disable;
uniform vec2 height_origin;
uniform float height_step;
uniform ivec2 height_cells;
uniform float water_surface;

// The lake shores (ShoreField, bound by VegetationMasks.bind): RG8, depth code and enclosure; the
// rect (x0, z0, x1, z1) in world units, the texel size in units, the drawn height per metre.
uniform bool shore_on = false;
uniform sampler2D shore_map : filter_nearest, repeat_disable, hint_default_black;
uniform vec4 shore_rect;
uniform float shore_texel;
uniform float shore_y_per_m;
#endif

// A compute pass (.glsl: Godot does not resolve nested includes there) includes it itself.
#ifndef SCATTER_COMPUTE
#include "res://assets/shaders/near_height.gdshaderinc"
#endif

// ShoreField.sample: depth (metres, positive in the water), the depth's slope and the enclosure at
// p (world units), bilinear over four texels; false when one has no data.
#ifdef SHORE_NEAR_RIVER
// The reed bands of the battle look (TASK-331): `river` is the distance code to a river's edge as
// well (channel B of the same texels; 255: none near).
#define SHORE_TEXEL vec3
#define SHORE_CHANNELS rgb
bool shore_sample_river(vec2 p, out float depth, out float slope, out float enclosure, out float river) {
	river = 255.0;
#else
#define SHORE_TEXEL vec2
#define SHORE_CHANNELS rg
bool shore_sample(vec2 p, out float depth, out float slope, out float enclosure) {
#endif
	depth = 0.0;
	slope = 0.0;
	enclosure = 0.0;
	if (!shore_on || p.x < shore_rect.x || p.y < shore_rect.y || p.x >= shore_rect.z || p.y >= shore_rect.w) {
		return false;
	}
	vec2 f = (p - shore_rect.xy) / shore_texel - vec2(0.5);
	ivec2 i = ivec2(floor(f));
	vec2 uv = f - vec2(i);
	ivec2 size = textureSize(shore_map, 0);
	if (i.x < 0 || i.y < 0 || i.x + 1 >= size.x || i.y + 1 >= size.y) {
		return false;
	}
	SHORE_TEXEL c00 = texelFetch(shore_map, i, 0).SHORE_CHANNELS * 255.0;
	if (round(c00.x) < 0.5) {
		return false; // most of the map: one fetch
	}
	SHORE_TEXEL c10 = texelFetch(shore_map, i + ivec2(1, 0), 0).SHORE_CHANNELS * 255.0;
	SHORE_TEXEL c01 = texelFetch(shore_map, i + ivec2(0, 1), 0).SHORE_CHANNELS * 255.0;
	SHORE_TEXEL c11 = texelFetch(shore_map, i + ivec2(1, 1), 0).SHORE_CHANNELS * 255.0;
	if (round(c00.x) < 0.5 || round(c10.x) < 0.5 || round(c01.x) < 0.5 || round(c11.x) < 0.5) {
		return false;
	}
	float k = 2.0 * SHORE_DEPTH_RANGE_M / 254.0;
	float d00 = (round(c00.x) - 1.0) * k - SHORE_DEPTH_RANGE_M;
	float d10 = (round(c10.x) - 1.0) * k - SHORE_DEPTH_RANGE_M;
	float d01 = (round(c01.x) - 1.0) * k - SHORE_DEPTH_RANGE_M;
	float d11 = (round(c11.x) - 1.0) * k - SHORE_DEPTH_RANGE_M;
	float texel_m = shore_texel * metres_per_unit;
	float gx = mix(d10 - d00, d11 - d01, uv.y) / texel_m;
	float gz = mix(d01 - d00, d11 - d10, uv.x) / texel_m;
	slope = length(vec2(gx, gz));
	depth = mix(mix(d00, d10, uv.x), mix(d01, d11, uv.x), uv.y);
	enclosure = mix(mix(c00.y, c10.y, uv.x), mix(c01.y, c11.y, uv.x), uv.y) / 255.0;
#ifdef SHORE_NEAR_RIVER
	if (min(min(c00.z, c10.z), min(c01.z, c11.z)) > 0.5) {
		river = mix(mix(c00.z, c10.z, uv.x), mix(c01.z, c11.z, uv.x), uv.y);
	}
#endif
	return true;
}

#ifdef SHORE_NEAR_RIVER
bool shore_sample(vec2 p, out float depth, out float slope, out float enclosure) {
	float river;
	return shore_sample_river(p, depth, slope, enclosure, river);
}
#endif

// ShrubRules._carr_at: flat, wet land within the lake band.
bool shore_carr(vec2 p) {
	float depth;
	float slope;
	float enclosure;
	return shore_sample(p, depth, slope, enclosure) && depth <= 0.0 && depth >= -SHORE_CARR_ABOVE_M && slope <= SHORE_CARR_MAX_SLOPE;
}

// TerrainLattice.mesh_height_at (as forest_impostor.gdshader).
float shrub_lattice_height(vec2 p) {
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

// The drawn ground under p: the near mesh where a near chunk is built, else `lattice`
// (near_height.gdshaderinc).
float shrub_drawn_ground(vec2 p, float lattice) {
	return near_drawn_ground(p, lattice);
}

// ShrubRules.point
vec2 shrub_point(ivec2 cell) {
	return veg_point(veg_cell_hash(shrub_seed, cell, SHRUB_POINT_SALT), cell, spacing, SHRUB_JITTER);
}

// VegetationMasks.texel: (-1, -1) outside the masks.
ivec2 shrub_texel(vec2 p) {
	ivec2 t = ivec2(floor((p - mask_area.xy) * mask_per_unit));
	ivec2 size = textureSize(habitat, 0);
	if (t.x < 0 || t.y < 0 || t.x >= size.x || t.y >= size.y) {
		return ivec2(-1);
	}
	return t;
}

// ShrubRules._crop_at: a crop (1), a balk (2) or nothing (0: unpainted, a meadow parcel, or a
// parcel texel where the land cover carries no parcel: the habitat texel's flags).
int shrub_crop(vec2 p) {
	ivec2 q = ivec2(floor((p * metres_per_unit - parcel_origin_m) / parcel_metres_per_pixel));
	ivec2 parcel_size = textureSize(parcels, 0);
	if (q.x < 0 || q.y < 0 || q.x >= parcel_size.x || q.y >= parcel_size.y) {
		return SHRUB_CROP_NONE;
	}
	vec4 texel = texelFetch(parcels, q, 0);
	int kind = int(round(texel.r * 255.0));
	if (kind == SHRUB_PARCEL_NONE || kind == SHRUB_PARCEL_MEADOW) {
		return SHRUB_CROP_NONE;
	}
	int flag = texel.b > 0.0 ? SHRUB_NO_REAL_PARCEL : SHRUB_NO_STRIP_PARCEL;
	ivec2 t = shrub_texel(p);
	int byte_value = t.x < 0 ? SHRUB_CODE_KEEP_OFF : int(round(texelFetch(habitat, t, 0).r * 255.0));
	if ((byte_value & flag) != 0) {
		return SHRUB_CROP_NONE;
	}
	return kind == SHRUB_PARCEL_BALK ? SHRUB_CROP_BALK : SHRUB_CROP_FIELD;
}

// ShrubRules.ground_at: shrub_habitat, but SHRUB_FOREST_FLOOR deep inside the forest.
int shrub_ground(vec2 p) {
	ivec2 t = shrub_texel(p);
	if (t.x < 0) {
		return SHRUB_NONE;
	}
	int byte_value = int(round(texelFetch(habitat, t, 0).r * 255.0));
	if (byte_value == SHRUB_CODE_KEEP_OFF) {
		return SHRUB_NONE;
	}
	int code = byte_value & SHRUB_CODE_MASK;
	bool field_edge = false;
	if (use_parcels) {
		int parcel = shrub_crop(p);
		if (parcel == SHRUB_CROP_BALK) {
			field_edge = true;
		} else if (parcel == SHRUB_CROP_FIELD) {
			vec2 offsets[4] = vec2[](
				vec2(parcel_strip, 0.0), vec2(-parcel_strip, 0.0), vec2(0.0, parcel_strip),
				vec2(0.0, -parcel_strip)
			);
			for (int k = 0; k < 4 && !field_edge; k++) {
				field_edge = shrub_crop(p + offsets[k]) != SHRUB_CROP_FIELD;
			}
			if (!field_edge) {
				return SHRUB_NONE;
			}
		}
	}
	int forest = int(round(texelFetch(forest_edge, t, 0).r * 255.0));
	if (forest >= SHRUB_EDGE_TO) {
		return SHRUB_FOREST_FLOOR;
	}
	if (forest >= SHRUB_EDGE_FROM) {
		return SHRUB_FOREST_EDGE;
	}
	// The open marsh round a mouth (BANK, TASK-229) carries reeds, not carr.
	if (code != SHRUB_CODE_BANK && shore_carr(p)) {
		return SHRUB_RIPARIAN_CARR;
	}
	if (code == SHRUB_CODE_HEDGE) {
		return SHRUB_HEDGE;
	}
	if (code == SHRUB_CODE_BANK) {
		return SHRUB_BANK;
	}
	if (code == SHRUB_CODE_HEATH) {
		return SHRUB_HEATH;
	}
	if (code >= SHRUB_CODE_RIPARIAN_OUTER && code <= SHRUB_CODE_RIPARIAN_NEAR) {
		return SHRUB_RIPARIAN_OUTER + (code - SHRUB_CODE_RIPARIAN_OUTER);
	}
	if (field_edge || code == SHRUB_CODE_FIELD_EDGE) {
		return SHRUB_FIELD_EDGE;
	}
	return SHRUB_MEADOW;
}

// ShrubRules.habitat_at
int shrub_habitat(vec2 p) {
	int ground_habitat = shrub_ground(p);
	return ground_habitat == SHRUB_FOREST_FLOOR ? SHRUB_NONE : ground_habitat;
}

// ShrubRules.clump_noise
float shrub_clump_noise(vec2 p) {
	return veg_value_noise(shrub_seed, p, noise_wavelength * SHRUB_CLUMP_WAVELENGTH_SHARE, SHRUB_CLUMP_SALT);
}

// ShrubRules._clump_density
float shrub_clump_density(vec2 p) {
	return SHRUB_CLUMP_DENSITY * smoothstep(SHRUB_CLUMP_FROM, SHRUB_CLUMP_TO, shrub_clump_noise(p));
}

// ShrubRules.chance
float shrub_chance(int kind_of_habitat, vec2 p) {
	float base = habitat_chance[kind_of_habitat];
	if (kind_of_habitat == SHRUB_HEATH || kind_of_habitat == SHRUB_MEADOW) {
		float n = veg_value_noise(shrub_seed, p, noise_wavelength, SHRUB_NOISE_SALT);
		if (kind_of_habitat == SHRUB_HEATH) {
			return base * (SHRUB_HEATH_NOISE_MIN + SHRUB_HEATH_NOISE_SPAN * n) * shrub_clump_density(p);
		}
		return base * smoothstep(SHRUB_MEADOW_NOISE_FROM, SHRUB_MEADOW_NOISE_TO, n) * shrub_clump_density(p);
	}
	if (kind_of_habitat == SHRUB_FOREST_EDGE) {
		int forest = int(round(texelFetch(forest_edge, shrub_texel(p), 0).r * 255.0));
		return base * shrub_clump_density(p) * (forest < SHRUB_FRONT_BELOW ? SHRUB_FRONT_BOOST : SHRUB_UNDER_SHARE);
	}
	if (kind_of_habitat == SHRUB_FIELD_EDGE) {
		return base * shrub_clump_density(p);
	}
	return base;
}

// ShrubRules.pick_kind
int shrub_pick_kind(int kind_of_habitat, float roll) {
	vec4 shares = kind_shares[kind_of_habitat];
	float acc = shares.x;
	if (roll < acc) {
		return 0;
	}
	acc += shares.y;
	if (roll < acc) {
		return 1;
	}
	acc += shares.z;
	if (roll < acc) {
		return 2;
	}
	acc += shares.w;
	if (roll < acc) {
		return 3;
	}
	vec2 trees = tree_shares[kind_of_habitat];
	acc += trees.x;
	if (roll < acc) {
		return 4;
	}
	acc += trees.y;
	if (roll < acc) {
		return 5;
	}
	return 3;
}

// ShrubRules.variant_of
int shrub_variant(ivec2 cell) {
	vec2 centre = (vec2(cell) + vec2(0.5)) * spacing;
	ivec2 chunk = ivec2(floor(centre / near_chunk));
	uint h = veg_cell_hash(shrub_seed, chunk, SHRUB_VARIANT_SALT);
	return min(int(veg_unit(h, 0) * float(SHRUB_VARIANTS)), SHRUB_VARIANTS - 1);
}

#ifdef TOWN_GREEN
// TownGreenMap.by_field
bool shrub_by_field(vec2 p) {
	const vec2 steps[5] = vec2[](vec2(0.0), vec2(-1.0, 0.0), vec2(1.0, 0.0), vec2(0.0, -1.0), vec2(0.0, 1.0));
	for (int k = 0; k < 5; k++) {
		if (shrub_crop(p + steps[k] * town_field_edge) != SHRUB_CROP_NONE) {
			return true;
		}
	}
	return false;
}

// ShrubRules.town_shrub (TASK-274c; only the compute pass knows the towns): 1 a shrub of the town
// habitat `found`, 0 none, -1 off the town ground (the rules of the open country decide).
int shrub_in_town(vec2 p, float roll, out int found) {
	ivec2 c = town_cell(p);
	int cell_class = town_class(c);
	found = town_habitat(c, cell_class);
	if (c.x < 0) {
		return -1;
	}
	int keep = town_keep(c);
	int otherwise = town_takes(c, cell_class) || keep >= TOWN_KEEP_PAVED ? 0 : -1;
	bool lawn = cell_class == TOWN_SOFT_FIRST && found != TOWN_GARDEN;
	if (found == TOWN_NONE || (lawn && town_lawn_scrub <= 0.0)) {
		return otherwise;
	}
	if (found == TOWN_GARDEN && town_house(c) < TOWN_BY_HOUSE) {
		return otherwise;
	}
	float density = found == TOWN_WASTE || found == TOWN_ROUGH ? shrub_clump_density(p) : 1.0;
	if (lawn) {
		// Bushes in groups on a mown lawn (the battle look's table only).
		density = shrub_clump_density(p) * town_lawn_scrub;
	}
	if (roll >= town_scrub_chance[found] * density || keep >= (found == TOWN_GARDEN ? TOWN_KEEP_TREES : TOWN_KEEP_PLANTS)) {
		return otherwise;
	}
	if (use_parcels && shrub_by_field(p)) {
		return otherwise;
	}
	return cell_class == 0 && shrub_ground(p) == SHRUB_NONE ? -1 : 1;
}
#endif

// ShrubRules.cell_shrub for a cell whose point `p` is known: false when the cell holds none.
// `ground` is the lattice height; kind, height and width (world units), yaw, the hue shift,
// value factor and the hand-over phase of the shrub.
bool shrub_at(
	ivec2 cell, vec2 p, out float ground, out int kind, out float height, out float width,
	out float yaw, out float hue, out float value, out float phase
) {
	ground = 0.0;
	kind = 0;
	height = 0.0;
	width = 0.0;
	yaw = 0.0;
	hue = 0.0;
	value = 1.0;
	phase = 0.0;
	if (p.x < mask_area.x || p.y < mask_area.y || p.x >= mask_area.z || p.y >= mask_area.w) {
		return false;
	}
	uint h = veg_cell_hash(shrub_seed, cell, SHRUB_VALUE_SALT);
	int town = -1;
	int town_found = 0;
#ifdef TOWN_GREEN
	town = shrub_in_town(p, veg_unit(h, SHRUB_PART_CHANCE), town_found);
	if (town == 0) {
		return false;
	}
#endif
	int kind_of_habitat = town > 0 ? SHRUB_NONE : shrub_ground(p);
	if (town < 0 && kind_of_habitat == SHRUB_NONE) {
		return false;
	}
	bool cover = false;
	if (town > 0) {
		cover = false;
	} else if (kind_of_habitat == SHRUB_FOREST_FLOOR || veg_unit(h, SHRUB_PART_CHANCE) >= shrub_chance(kind_of_habitat, p)) {
		// No shrub: the ground cover's own roll (TASK-275k).
		int forest = int(round(texelFetch(forest_edge, shrub_texel(p), 0).r * 255.0));
		if (veg_unit(h, SHRUB_PART_COVER) >= (forest >= SHRUB_FRONT_BELOW ? cover_chance.x : cover_chance.y)) {
			return false;
		}
		cover = true;
	}
	// Off the buildings (TASK-195b): before the lattice and the shape.
	if (building_blocked(p)) {
		return false;
	}
	ground = shrub_lattice_height(p);
	if (ground < min_ground) {
		return false;
	}
	if (cover) {
		kind = 0;
		height = mix(SHRUB_COVER_HEIGHT_MIN_M, SHRUB_COVER_HEIGHT_MAX_M, veg_unit(h, SHRUB_PART_HEIGHT)) / metres_per_unit;
	} else {
		float pick = veg_unit(h, SHRUB_PART_KIND);
		kind = shrub_pick_kind(kind_of_habitat, pick);
		vec2 range = kind_heights[kind];
#ifdef TOWN_GREEN
		if (town > 0) {
			vec3 upto = town_scrub_kinds[town_found];
			kind = pick < upto.x ? 0 : (pick < upto.y ? 1 : (pick < upto.z ? 3 : 2));
			range = kind == 2 ? town_thuja_height : kind_heights[kind];
		}
#endif
		float grown = pow(veg_unit(h, SHRUB_PART_HEIGHT), SHRUB_HEIGHT_SKEW)
			* mix(SHRUB_CLUMP_SIZE_MIN, SHRUB_CLUMP_SIZE_MAX, shrub_clump_noise(p));
		height = mix(range.x, range.y, clamp(grown, 0.0, 1.0));
	}
	width = height * kind_width_share[kind] * (SHRUB_WIDTH_MIN + SHRUB_WIDTH_SPAN * veg_unit(h, SHRUB_PART_WIDTH));
	yaw = veg_unit(h, SHRUB_PART_YAW) * 6.2831853;
	hue = (veg_unit(h, SHRUB_PART_HUE) * 2.0 - 1.0) * SHRUB_HUE_SHIFT;
	value = mix(SHRUB_VALUE_MIN, SHRUB_VALUE_MAX, veg_unit(h, SHRUB_PART_VALUE));
	phase = veg_unit(h, SHRUB_PART_PHASE);
	return true;
}
