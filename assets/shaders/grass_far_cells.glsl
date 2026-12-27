#[compute]
#version 450

// The grass bands of the real-scale countryside, compacted on the GPU (TASK-244: the far band;
// TASK-249: the near core too, `core_band`; GpuGrassField with a RenderingDevice,
// CompactedScatterLayer): one thread per cell of the band's grid (a square window around the
// camera) derives the cell's clump exactly as grass_gpu.gdshader does (grass_rules.gdshaderinc:
// the habitat, chance, kind, size; the damage field; the drawn ground; the far band's outer keep
// share by the tuft's own fade roll; the core's ring, VegetationRing: inside it, the far band only
// where it has grown in) and a clump in view (the frustum, no shadow: the grass casts none) is
// appended to the list of its card kind (far: 0 grass, 1 reeds, 2 water lilies; core: 0 grass, 1
// flowers with their colour in the custom data, 2 reeds, 3 water lilies), drawn by
// grass_compacted.gdshader (which sinks / grows them by the ring every frame). The vertex work of
// a clump is its few vertices, not the whole rule per vertex of every cell. The GDScript
// reference: GrassRules.cell_clump (GpuGrassField.far_tuft).

#include "res://assets/shaders/scatter_compute.gdshaderinc"
#include "res://assets/shaders/building_mask.gdshaderinc"
// The building mask (TASK-195b): linear window layout; edit this line after changing the include.

// GpuGrassField.compute_block() (Std430Block; tests/unit/test_gpu_grass_field.gd checks the text).
layout(set = 0, binding = 3, std430) restrict readonly buffer GrassRules {
	uint shrub_seed;
	float spacing;
	float noise_wavelength;
	float parcel_strip;
	float near_chunk;
	float min_ground;
	float metres_per_unit;
	vec2 cover_chance;
	float habitat_chance[11];
	vec4 kind_shares[11];
	vec2 tree_shares[11];
	vec2 kind_heights[6];
	float kind_width_share[6];
	vec3 kind_colors[6];
	vec4 mask_area;
	float mask_per_unit;
	bool use_parcels;
	vec2 parcel_origin_m;
	float parcel_metres_per_pixel;
	vec2 height_origin;
	float height_step;
	ivec2 height_cells;
	float water_surface;
	bool shore_on;
	vec4 shore_rect;
	float shore_texel;
	float shore_y_per_m;
	bool use_near;
	vec2 near_origin;
	float near_step;
	float damage_on;
	vec4 damage_rect;
	float damage_depth_max;
	uint grass_seed;
	float grass_spacing;
	float patch_wavelength;
	float flower_wavelength;
	float dry_wavelength;
	float bare_wavelength;
	float flower_cell;
	float flower_share;
	float max_slope;
	float shore_height;
	float grass_chance[11];
	float card_height;
	float bare_thinning;
	float dry_stalk_share;
	float nettle_share;
	vec2 tall_range;
	float edge_tall_bonus;
	float bank_reeds;
	vec2 flower_range;
	float flower_dominance;
	float kind_height[6];
	vec2 flower_height;
	float flower_cumulative[8];
	vec3 flower_colors[8];
	int flower_count;
	float grass_reach;
	float core_reach;
	float fade_from;
	float far_fade_from;
	float size_k;
	float reed_width_k;
	float card_width;
	float burnt_height;
	float far_margin;
	bool lake_reeds_off;
	bool core_band;
	vec4 grass_ring;
};

layout(set = 0, binding = 4) uniform sampler2D habitat;
layout(set = 0, binding = 5) uniform sampler2D forest_edge;
layout(set = 0, binding = 6) uniform sampler2D parcels;
layout(set = 0, binding = 7) uniform sampler2D heights;
layout(set = 0, binding = 8) uniform sampler2D shore_map;
layout(set = 0, binding = 9) uniform sampler2D near_heights;
layout(set = 0, binding = 10) uniform sampler2D damage_map;

// Godot resolves no nested include in a .glsl: the includes of grass_rules, in order.
#include "res://assets/shaders/forest_hash.gdshaderinc"
#include "res://assets/shaders/vegetation_hash.gdshaderinc"
#include "res://assets/shaders/damage_field.gdshaderinc"
#include "res://assets/shaders/near_height.gdshaderinc"
#include "res://assets/shaders/shrub_rules.gdshaderinc"
#include "res://assets/shaders/grass_rules.gdshaderinc"
#include "res://assets/shaders/vegetation_ring.gdshaderinc"

// Added to the kind in INSTANCE_CUSTOM.b of a charred tuft (grass_compacted.gdshader).
const float BURNT_FLAG = 8.0;
// A lily pad's size over the clump card width (GpuGrassField.LILY_SIZE_K).
const float LILY_SIZE_K = 2.0;

void main() {
	ivec2 cell;
	if (!scatter_cell(cell)) {
		return;
	}
	vec3 cam = scatter_camera.xyz;
	vec2 p = grass_point(cell);
	// Beyond the band's reach on the ground plane already: no texture reads.
	if (distance(p, cam.xz) >= grass_reach) {
		return;
	}
	float ground;
	int kind;
	float height;
	float scale;
	float yaw;
	float tint;
	float dry;
	float phase;
	float fade;
	vec3 flower_colour;
	float lift;
	bool wet;
	if (!grass_at(cell, p, ground, kind, height, scale, yaw, tint, dry, phase, fade, flower_colour, lift, wet)) {
		return;
	}
	// The lake reeds belong to the two reed bands; a far flower is a grass clump of its colour.
	if (lake_reeds_off && wet && kind == GRASS_REED) {
		return;
	}
	int list = kind == GRASS_REED ? 1 : (kind == GRASS_LILY ? 2 : 0);
	if (core_band) {
		list = kind == GRASS_FLOWER ? 1 : (kind == GRASS_REED ? 2 : (kind == GRASS_LILY ? 3 : 0));
	}
	vec3 origin = vec3(p.x, shrub_drawn_ground(p, ground) + lift, p.y);
	float d = distance(origin, cam);
	if (d >= grass_reach || (!core_band && fade >= grass_keep_share(d, core_reach, grass_reach, fade_from, far_fade_from, true))) {
		return;
	}
	// The core's ring (TASK-249): a core clump beyond it, or a far tuft inside it, has no height.
	float ring_k = veg_ring_height(shrub_seed, d * metres_per_unit, p * metres_per_unit, grass_ring);
	if ((core_band ? ring_k : 1.0 - ring_k) <= 0.0) {
		return;
	}
	bool flower_list = core_band && list == 1;
	bool lily_list = list == (core_band ? 3 : 2);
	// The damage field (TASK-238): gone or charred by the tuft's own threshold; a burnt lily or
	// flower goes.
	vec4 damage = damage_sample(p);
	int damage_state = damage_item_state(damage.b, damage_item_threshold(cell));
	if (damage_state == DAMAGE_REMOVED || (damage_state == DAMAGE_BURNT && (lily_list || flower_list))) {
		return;
	}
	height *= damage_lane_height(damage);
	bool burnt = damage_state == DAMAGE_BURNT;
	if (burnt) {
		height *= burnt_height;
	}
	bool reed_list = list == (core_band ? 2 : 1);
	float width = scale * size_k * (reed_list ? reed_width_k : 1.0);
	float tall = scale * height * card_height;
	float wide = width * card_width * (lily_list ? LILY_SIZE_K : 1.0);
	// The tuft's bounding sphere: its card box and the wind.
	vec3 centre = origin + vec3(0.0, 0.5 * tall, 0.0);
	if (!scatter_sphere_in_view(centre, 0.5 * length(vec3(wide, tall, wide)) + far_margin, vec3(0.0))) {
		return;
	}
	vec4 custom = vec4(tint, dry, float(kind) + (burnt ? BURNT_FLAG : 0.0), phase);
	if (flower_list) {
		custom = vec4(flower_colour, phase);
	}
	scatter_emit(list, scatter_upright(yaw, width, scale * height), origin, custom);
}
