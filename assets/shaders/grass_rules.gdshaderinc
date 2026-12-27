// Where the near grass of the real-scale countryside grows (TASK-217b, ADR 0033): the GLSL twin of
// GrassRules (src/presentation/grass_rules.gd, the reference the tests use), used by
// grass_gpu.gdshader. A clump is a pure function of its grid cell (vegetation_hash.gdshaderinc)
// and the map textures. Where one may stand (habitat, crop interiors, keep-off) is the shrubs'
// question, so this includes shrub_rules.gdshaderinc (its uniforms are bound by GrassRules.bind
// through ShrubRules.bind). tests/unit/test_grass_rules.gd checks the constants below against the
// GDScript ones; the tables are uniforms. Change both together.

// A compute pass (.glsl: Godot does not resolve nested includes there) includes it itself.
#ifndef SCATTER_COMPUTE
#include "res://assets/shaders/shrub_rules.gdshaderinc"
#endif

const uint GRASS_POINT_SALT = 27137u; // 0x6A01
const uint GRASS_VALUE_SALT = 27138u; // 0x6A02
const uint GRASS_GROUP_SALT = 27139u; // 0x6A03
const uint GRASS_PATCH_SALT = 27153u; // 0x6A11
const uint GRASS_DRY_SALT = 27154u; // 0x6A12
const uint GRASS_BARE_SALT = 27155u; // 0x6A13
const uint GRASS_FLOWER_SALT = 27156u; // 0x6A14
const int GRASS_PART_CHANCE = 0;
const int GRASS_PART_KIND = 1;
const int GRASS_PART_TALL = 2;
const int GRASS_PART_SCALE = 3;
const int GRASS_PART_YAW = 4;
const int GRASS_PART_TINT = 5;
const int GRASS_PART_REED = 6;
const float GRASS_REED_MAX_SLOPE = 0.176;
const int GRASS_PART_FLOWER = 7;
const int GRASS_PART_FLOWER_HEIGHT = 8;
const int GRASS_PART_FLOWER_ROLL = 9;
const int GRASS_PART_FADE = 10;
const int GRASS_PART_PHASE = 11;
const float GRASS_JITTER = 0.9;
const float GRASS_OCTAVE_FREQUENCY = 2.03;
const float GRASS_OCTAVE_AMPLITUDE = 0.5;
// TerrainSplat: dirt patches, dry grass (and the dry layer's top weight), GrassPlanner scale range.
const float GRASS_DIRT_FROM = 0.8;
const float GRASS_DIRT_TO = 0.95;
const float GRASS_DRY_FROM = 0.55;
const float GRASS_DRY_TO = 0.75;
const float GRASS_DRY_MAX = 0.75;
const float GRASS_SCALE_MIN = 0.7;
const float GRASS_SCALE_RANGE = 0.6;
const int GRASS_MAX_GROUPS = 8;
// GrassRules.Kind
const int GRASS_SHORT = 0;
const int GRASS_TALL = 1;
const int GRASS_DRY_STALK = 2;
const int GRASS_NETTLE = 3;
const int GRASS_REED = 4;
const int GRASS_FLOWER = 5;
const int GRASS_LILY = 6;
// ShoreField (TASK-223k): reeds in the shallows and lilies on the water (GrassRules.water_clump).
const uint GRASS_REED_GAP_SALT = 27157u; // 0x6A15
const uint GRASS_LILY_SALT = 27158u; // 0x6A16
const float SHORE_REED_DEPTH_MAX_M = 1.2;
const float SHORE_REED_PEAK_FROM_M = 0.1;
const float SHORE_REED_PEAK_TO_M = 0.9;
const float SHORE_REED_MAX_SLOPE = 0.268;
const float SHORE_REED_CHANCE = 1.0;
const float SHORE_REED_GAP_WAVELENGTH_M = 35.0;
const float SHORE_REED_GAP_FROM = 0.3;
const float SHORE_REED_GAP_TO = 0.45;
// ShoreField.MARSH_REED_ABOVE_M: bank reeds on land this low over a lake (a mouth's marsh) are lake reeds.
const float SHORE_MARSH_REED_ABOVE_M = 1.0;
const vec2 SHORE_REED_ABOVE_M = vec2(1.3, 2.3);
const float SHORE_LILY_DEPTH_FROM_M = 0.5;
const float SHORE_LILY_DEPTH_TO_M = 2.0;
const float SHORE_LILY_SHELTER_FROM = 0.3;
const float SHORE_LILY_SHELTER_TO = 0.6;
const float SHORE_LILY_CHANCE = 0.25;
const float SHORE_LILY_PATCH_WAVELENGTH_M = 22.0;
const float SHORE_LILY_PATCH_FROM = 0.55;
const float SHORE_LILY_PATCH_TO = 0.75;
// Lilies float this far above the water (metres).
const float SHORE_LILY_LIFT_M = 0.03;

// Every uniform below is set by GrassRules.bind. A compute pass (SCATTER_COMPUTE,
// grass_far_cells.glsl) declares the same names itself, in a storage block
// (GpuGrassField.GRASS_FIELDS), except the colour tables at the end (kind_target, kind_mix, reed_dry), which only the spatial shaders read.
#ifndef SCATTER_COMPUTE
uniform uint grass_seed;
uniform float grass_spacing;
uniform float patch_wavelength;
uniform float flower_wavelength;
uniform float dry_wavelength;
uniform float bare_wavelength;
uniform float flower_cell;
uniform float flower_share;
uniform float max_slope;
uniform float shore_height;
// Chance of a cell per ShrubRules.Habitat.
uniform float grass_chance[11];
// The height of the grass card in world units (GrassField.CARD_HEIGHT x the grass scale).
uniform float card_height;
uniform float bare_thinning;
uniform float dry_stalk_share;
uniform float nettle_share;
uniform vec2 tall_range;
uniform float edge_tall_bonus;
uniform float bank_reeds;
uniform vec2 flower_range;
uniform float flower_dominance;
// Vertical multiplier per kind; a flower's range.
uniform float kind_height[6];
uniform vec2 flower_height;
// Flower species groups: cumulative shares, linear colours, count.
uniform float flower_cumulative[8];
uniform vec3 flower_colors[8];
uniform int flower_count;
// The linear colour a kind's mix pulls the ground colour towards and the mix; the dry reed colour.
uniform vec3 kind_target[6];
uniform float kind_mix[6];
uniform vec3 reed_dry;
#endif

// GrassRules.keep_share (TASK-224, TASK-249): the share of its clumps a band keeps at distance d;
// a clump is drawn when its fade roll is below it. A near band (the lake reeds) thins out over
// fade_from..1 x core; the far band (grid of grass_far_cell_m, wider clumps) keeps every clump up
// to far_fade_from x reach and thins out to none at reach (it grows in over the core's ring by
// height instead, VegetationRing: no clump is dropped there).
float grass_keep_share(float d, float core, float reach, float fade_from, float far_fade_from, bool far) {
	if (!far) {
		return 1.0 - smoothstep(fade_from * core, core, d);
	}
	return 1.0 - smoothstep(far_fade_from * reach, reach, d);
}

// GrassRules.impostor_drawn
bool grass_impostor_drawn(float d, float far_reach, float far_fade_from, float reach, float fade_from, float fade) {
	float far_keep = 1.0 - smoothstep(far_fade_from * far_reach, far_reach, d);
	float keep = 1.0 - smoothstep(fade_from * reach, reach, d);
	return fade >= far_keep && fade < keep;
}

// GrassRules.fbm
float grass_fbm(vec2 p, float wavelength, uint salt) {
	float a = veg_value_noise(grass_seed, p, wavelength, salt);
	float b = veg_value_noise(grass_seed, p, wavelength / GRASS_OCTAVE_FREQUENCY, salt + 1u);
	return (a + GRASS_OCTAVE_AMPLITUDE * b) / (1.0 + GRASS_OCTAVE_AMPLITUDE);
}

// GrassRules.point (two unit values; veg_point's 16-bit halves placed every clump far off its cell on D3D12)
vec2 grass_point(ivec2 cell) {
	uint h = veg_cell_hash(grass_seed, cell, GRASS_POINT_SALT);
	return (vec2(cell) + vec2(0.5) + GRASS_JITTER * vec2(veg_unit(h, 0) - 0.5, veg_unit(h, 1) - 0.5)) * grass_spacing;
}

// The lattice height at vertex (i, j), as shrub_lattice_height reads it.
float grass_vertex(int i, int j) {
	ivec2 v = ivec2(clamp(i, 0, height_cells.x), clamp(j, 0, height_cells.y));
	return max(texelFetch(heights, v, 0).r, water_surface);
}

// GrassRules.lattice_slope: the steepness of the lattice triangle under p.
float grass_lattice_slope(vec2 p) {
	vec2 f = (p - height_origin) / height_step;
	int i = int(floor(f.x));
	int j = int(floor(f.y));
	float u = f.x - float(i);
	float v = f.y - float(j);
	float ha = grass_vertex(i, j);
	float hb = grass_vertex(i + 1, j);
	float hc = grass_vertex(i, j + 1);
	vec2 gradient;
	if (u + v <= 1.0) {
		gradient = vec2(hb - ha, hc - ha);
	} else {
		float hd = grass_vertex(i + 1, j + 1);
		gradient = vec2(hd - hc, hd - hb);
	}
	return length(gradient) / height_step;
}

// GrassRules.pick_group
int grass_pick_group(float roll) {
	for (int k = 0; k < GRASS_MAX_GROUPS; k++) {
		if (roll < flower_cumulative[k]) {
			return min(k, flower_count - 1);
		}
	}
	return flower_count - 1;
}

// GrassRules.flower_group
int grass_flower_group(vec2 p, float roll) {
	if (roll >= flower_dominance) {
		return grass_pick_group((roll - flower_dominance) / (1.0 - flower_dominance));
	}
	ivec2 cell = ivec2(floor(p / flower_cell));
	return grass_pick_group(veg_unit(veg_cell_hash(grass_seed, cell, GRASS_GROUP_SALT), 0));
}

// GrassRules.pick_kind
int grass_pick_kind(int habitat_kind, vec2 p, uint h, float dry, float bare, float slope) {
	bool in_edge = habitat_kind == SHRUB_FOREST_EDGE;
	if (habitat_kind == SHRUB_BANK || habitat_kind == SHRUB_RIPARIAN_NEAR) {
		bool level = habitat_kind == SHRUB_BANK || slope <= GRASS_REED_MAX_SLOPE;
		if (level && veg_unit(h, GRASS_PART_REED) < bank_reeds) {
			return GRASS_REED;
		}
	} else if (habitat_kind == SHRUB_MEADOW && bare < 0.5 && flower_share > 0.0) {
		float cluster = smoothstep(flower_range.x, flower_range.y, grass_fbm(p, flower_wavelength, GRASS_FLOWER_SALT));
		if (veg_unit(h, GRASS_PART_FLOWER) < flower_share * cluster) {
			return GRASS_FLOWER;
		}
	}
	float roll = veg_unit(h, GRASS_PART_KIND);
	if (roll < dry * dry_stalk_share) {
		return GRASS_DRY_STALK;
	}
	if (in_edge && roll >= 1.0 - nettle_share) {
		return GRASS_NETTLE;
	}
	float tall = smoothstep(tall_range.x, tall_range.y, grass_fbm(p, patch_wavelength, GRASS_PATCH_SALT));
	if (in_edge) {
		tall += edge_tall_bonus;
	}
	if (veg_unit(h, GRASS_PART_TALL) < clamp(tall, 0.0, 1.0)) {
		return GRASS_TALL;
	}
	return GRASS_SHORT;
}

// ShoreField.reed_density
float shore_reed_density(float depth, float slope, float gap_noise) {
	if (depth <= 0.0 || depth >= SHORE_REED_DEPTH_MAX_M || slope > SHORE_REED_MAX_SLOPE) {
		return 0.0;
	}
	float band = smoothstep(0.0, SHORE_REED_PEAK_FROM_M, depth) * (1.0 - smoothstep(SHORE_REED_PEAK_TO_M, SHORE_REED_DEPTH_MAX_M, depth));
	return band * smoothstep(SHORE_REED_GAP_FROM, SHORE_REED_GAP_TO, gap_noise);
}

// ShoreField.lily_chance
float shore_lily_chance(float depth, float enclosure, float patch_noise) {
	if (depth < SHORE_LILY_DEPTH_FROM_M || depth > SHORE_LILY_DEPTH_TO_M) {
		return 0.0;
	}
	return SHORE_LILY_CHANCE * smoothstep(SHORE_LILY_SHELTER_FROM, SHORE_LILY_SHELTER_TO, enclosure) * smoothstep(SHORE_LILY_PATCH_FROM, SHORE_LILY_PATCH_TO, patch_noise);
}

// GrassRules.water_clump: the reed or the lily of a cell whose point lies in the water of a lake
// (`depth` metres). Reeds stand on the bed, a lily floats `lift` (world units) above it.
bool grass_water_at(
	ivec2 cell, vec2 p, float depth, float slope, float enclosure, float river, out float ground, out int kind,
	out float height, out float scale, out float yaw, out float tint, out float dry, out float phase,
	out float fade, out float lift
) {
	uint h = veg_cell_hash(grass_seed, cell, GRASS_VALUE_SALT);
	float gap = veg_value_noise(grass_seed, p, SHORE_REED_GAP_WAVELENGTH_M / metres_per_unit, GRASS_REED_GAP_SALT);
	float roll = veg_unit(h, GRASS_PART_CHANCE);
	float reed = SHORE_REED_CHANCE * shore_reed_density(depth, slope, gap);
#ifdef SCENE_LOOK
	// A lake's belt opens for a river before the blocks without data begin.
	reed = scene_reed_at(depth, slope, p * metres_per_unit) * scene_reed_opening(scene_river_metres(river));
#endif
	if (roll < reed) {
		kind = GRASS_REED;
	} else {
		float lily_patch = veg_value_noise(grass_seed, p, SHORE_LILY_PATCH_WAVELENGTH_M / metres_per_unit, GRASS_LILY_SALT);
		if (veg_unit(h, GRASS_PART_FLOWER) >= shore_lily_chance(depth, enclosure, lily_patch)) {
			return false;
		}
		kind = GRASS_LILY;
	}
	ground = shrub_lattice_height(p);
	scale = GRASS_SCALE_MIN + GRASS_SCALE_RANGE * veg_unit(h, GRASS_PART_SCALE);
	yaw = veg_unit(h, GRASS_PART_YAW) * 6.2831853;
	tint = veg_unit(h, GRASS_PART_TINT);
	phase = veg_unit(h, GRASS_PART_PHASE);
	fade = veg_unit(h, GRASS_PART_FADE);
	dry = 0.0;
	lift = 0.0;
	height = 1.0;
	if (kind == GRASS_REED) {
		dry = smoothstep(GRASS_DRY_FROM, GRASS_DRY_TO, grass_fbm(p, dry_wavelength, GRASS_DRY_SALT));
		float metres = depth + mix(SHORE_REED_ABOVE_M.x, SHORE_REED_ABOVE_M.y, veg_unit(h, GRASS_PART_FLOWER_HEIGHT));
		height = metres * shore_y_per_m / (card_height * scale);
	} else {
		lift = (depth + SHORE_LILY_LIFT_M) * shore_y_per_m;
	}
	return true;
}

#ifdef SCENE_LOOK
// The reed of a cell on the shore of a river (`river`: scene_river_shore), low on narrow water.
bool grass_river_at(
	ivec2 cell, vec2 p, vec2 river, out float ground, out int kind, out float height, out float scale,
	out float yaw, out float tint, out float dry, out float phase, out float fade
) {
	uint h = veg_cell_hash(grass_seed, cell, GRASS_VALUE_SALT);
	kind = GRASS_REED;
	if (veg_unit(h, GRASS_PART_CHANCE) >= scene_river_reed_at(river, p * metres_per_unit)) {
		return false;
	}
	ground = shrub_lattice_height(p);
	scale = GRASS_SCALE_MIN + GRASS_SCALE_RANGE * veg_unit(h, GRASS_PART_SCALE);
	yaw = veg_unit(h, GRASS_PART_YAW) * 6.2831853;
	tint = veg_unit(h, GRASS_PART_TINT);
	phase = veg_unit(h, GRASS_PART_PHASE);
	fade = veg_unit(h, GRASS_PART_FADE);
	dry = smoothstep(GRASS_DRY_FROM, GRASS_DRY_TO, grass_fbm(p, dry_wavelength, GRASS_DRY_SALT));
	// The bed falls away from the bank; reeds are half as high on a brook.
	float depth = clamp(-river.x * 0.4, 0.0, 0.7);
	float metres = depth + mix(SHORE_REED_ABOVE_M.x, SHORE_REED_ABOVE_M.y, veg_unit(h, GRASS_PART_FLOWER_HEIGHT)) * mix(0.5, 1.0, smoothstep(1.0, 4.0, river.y));
	height = metres * shore_y_per_m / (card_height * scale);
	return true;
}
#endif

// GrassRules.cell_clump for a cell whose point `p` is known: false when the cell holds none.
// `ground` is the lattice height; the kind, the vertical multiplier of the kind, the scale, yaw,
// tint roll, the dry share, the hand-over phase and the fade roll of the clump, the colour of a
// flower.
bool grass_at(
	ivec2 cell, vec2 p, out float ground, out int kind, out float height, out float scale,
	out float yaw, out float tint, out float dry, out float phase, out float fade,
	out vec3 flower_colour, out float lift, out bool wet
) {
	ground = 0.0;
	kind = 0;
	height = 1.0;
	scale = 1.0;
	yaw = 0.0;
	tint = 0.5;
	dry = 0.0;
	phase = 0.0;
	fade = 0.0;
	flower_colour = vec3(1.0);
	lift = 0.0;
	wet = false;
	if (p.x < mask_area.x || p.y < mask_area.y || p.x >= mask_area.z || p.y >= mask_area.w) {
		return false;
	}
	float depth;
	float shore_slope;
	float enclosure;
	float river_code = 255.0;
#ifdef SCENE_LOOK
	bool on_shore = shore_sample_river(p, depth, shore_slope, enclosure, river_code);
#else
	bool on_shore = shore_sample(p, depth, shore_slope, enclosure);
#endif
	if (on_shore && depth > 0.0) {
		wet = true;
		return grass_water_at(cell, p, depth, shore_slope, enclosure, river_code, ground, kind, height, scale, yaw, tint, dry, phase, fade, lift);
	}
#ifdef SCENE_LOOK
	// The reeds of a river (TASK-331), in the bands of the lakes' reeds.
	vec2 river = scene_river_shore(shore_map, shore_rect, shore_texel, p);
	if (river.x < SCENE_RIVER_REED_LAND_M) {
		wet = true;
		return grass_river_at(cell, p, river, ground, kind, height, scale, yaw, tint, dry, phase, fade);
	}
#endif
	int habitat_kind = shrub_habitat(p);
	if (habitat_kind == SHRUB_NONE) {
		return false;
	}
	uint h = veg_cell_hash(grass_seed, cell, GRASS_VALUE_SALT);
	float bare = smoothstep(GRASS_DIRT_FROM, GRASS_DIRT_TO, grass_fbm(p, bare_wavelength, GRASS_BARE_SALT));
	float keep = grass_chance[habitat_kind] * (1.0 - bare_thinning * bare);
	if (veg_unit(h, GRASS_PART_CHANCE) >= keep) {
		return false;
	}
	// Off the buildings (TASK-195b): before the lattice and the shape.
	if (building_blocked(p)) {
		return false;
	}
	ground = shrub_lattice_height(p);
	if (ground <= shore_height) {
		return false;
	}
	float slope = grass_lattice_slope(p);
	if (slope > max_slope) {
		return false;
	}
	dry = smoothstep(GRASS_DRY_FROM, GRASS_DRY_TO, grass_fbm(p, dry_wavelength, GRASS_DRY_SALT));
	kind = grass_pick_kind(habitat_kind, p, h, dry, bare, slope);
	// The reeds of the marsh by a lake (a mouth, TASK-229) belong to the lake reed bands (seen far).
	wet = kind == GRASS_REED && habitat_kind == SHRUB_BANK && on_shore && depth > -SHORE_MARSH_REED_ABOVE_M;
	height = kind_height[kind];
	if (kind == GRASS_FLOWER) {
		height = mix(flower_height.x, flower_height.y, veg_unit(h, GRASS_PART_FLOWER_HEIGHT));
		int group = grass_flower_group(p, veg_unit(h, GRASS_PART_FLOWER_ROLL));
		flower_colour = flower_colors[group];
	}
	scale = GRASS_SCALE_MIN + GRASS_SCALE_RANGE * veg_unit(h, GRASS_PART_SCALE);
	yaw = veg_unit(h, GRASS_PART_YAW) * 6.2831853;
	tint = veg_unit(h, GRASS_PART_TINT);
	phase = veg_unit(h, GRASS_PART_PHASE);
	fade = veg_unit(h, GRASS_PART_FADE);
	return true;
}
