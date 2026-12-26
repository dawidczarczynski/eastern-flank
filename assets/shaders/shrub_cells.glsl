#[compute]
#version 450

// The near shrubs of the real-scale countryside, compacted on the GPU (TASK-236; ShrubField with a
// RenderingDevice, CompactedScatterLayer): one thread per shrub cell of a square window around
// the camera derives the cell's shrub exactly as shrub_mesh.gdshader's placed_instance does
// (shrub_rules.gdshaderinc: habitat, chance, kind, size; the damage field; the drawn ground; the hand-over to
// the impostors at the shrub's own point of the band around the mesh range) and a shrub in view
// (scatter_in_view: the frustum, its shadow swept away from the sun) is appended to the list of
// its model (source species x variant), drawn by shrub_compacted.gdshader. The GDScript reference:
// ShrubRules.cell_shrub (ShrubField.chunk_shrubs).
// Godot imports a .glsl again only when its own text changes, not an include's: after a change of
// shrub_rules.gdshaderinc, touch this header (TASK-246: the group noise on open land and forest edges, the size spread;
// TASK-253b: the impostors' size floor; TASK-275k: the ground cover; TASK-274c: the towns, gardens end at the fields).

#include "res://assets/shaders/scatter_compute.gdshaderinc"
#include "res://assets/shaders/building_mask.gdshaderinc"
// The building mask (TASK-195b): linear window layout; edit this line after changing the include.

// ShrubField.RULES_FIELDS (Std430Block; tests/unit/test_compacted_scatter_layer.gd checks the text).
layout(set = 0, binding = 3, std430) restrict readonly buffer ShrubRules {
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
	int kind_source[6];
	vec2 model_sizes[12];
	float mesh_reach;
	float hand_over_share;
	float sink;
	bool impostor_pass;
	float impostor_reach;
	vec4 source_sizes[12];
	float speck_min_angle;
	bool town_on;
	vec2 town_origin;
	float town_per_unit;
	int town_habitat_by_zone[27];
	int town_habitat_by_place[7];
	int town_open_by_zone[9];
	float town_field_edge;
	float town_scrub_chance[6];
	float town_lawn_scrub;
	vec3 town_scrub_kinds[6];
	vec2 town_thuja_height;
};

layout(set = 0, binding = 4) uniform sampler2D habitat;
layout(set = 0, binding = 5) uniform sampler2D forest_edge;
layout(set = 0, binding = 6) uniform sampler2D parcels;
layout(set = 0, binding = 7) uniform sampler2D heights;
layout(set = 0, binding = 8) uniform sampler2D shore_map;
layout(set = 0, binding = 9) uniform sampler2D near_heights;
layout(set = 0, binding = 10) uniform sampler2D damage_map;
layout(set = 0, binding = 11) uniform sampler2D town_classes;
layout(set = 0, binding = 12) uniform sampler2D town_zones;
layout(set = 0, binding = 13) uniform sampler2D town_places;
layout(set = 0, binding = 14) uniform sampler2D town_keep_map;
layout(set = 0, binding = 15) uniform sampler2D town_houses;

// Godot resolves no nested include in a .glsl: shrub_rules' own includes, in order.
#include "res://assets/shaders/forest_hash.gdshaderinc"
#include "res://assets/shaders/vegetation_hash.gdshaderinc"
#include "res://assets/shaders/damage_field.gdshaderinc"
#include "res://assets/shaders/near_height.gdshaderinc"
#include "res://assets/shaders/town_green.gdshaderinc"
#define TOWN_GREEN
#include "res://assets/shaders/shrub_rules.gdshaderinc"
#include "res://assets/shaders/speck_look.gdshaderinc"

// The impostor pass (impostor_pass): the shrubs between their own points of the hand-over band
// around the mesh range and of the band around the impostor range (impostor_in_band of
// tree_impostor_view.gdshaderinc; the shrubs' material leaves full_cap / full_reach at their
// no-cap defaults), in view, one list: the quad's data in the transform (see
// shrub_impostor_body.gdshaderinc). They cast no shadow, so no sweep.
void impostor(ivec2 cell, vec2 p, vec3 cam) {
	if (distance(p, cam.xz) >= impostor_reach * (1.0 + hand_over_share)) {
		return;
	}
	float ground;
	int kind;
	float height;
	float width;
	float yaw;
	float hue;
	float value;
	float phase;
	if (!shrub_at(cell, p, ground, kind, height, width, yaw, hue, value, phase)) {
		return;
	}
	// The damage field (TASK-238): gone or charred by the shrub's own threshold.
	int damage_state = damage_item_at(p, cell);
	if (damage_state == DAMAGE_REMOVED) {
		return;
	}
	if (damage_state == DAMAGE_BURNT) {
		value *= DAMAGE_BURNT_VALUE;
	}
	vec3 origin = vec3(p.x, shrub_drawn_ground(p, ground) - sink, p.y);
	float d = distance(origin, cam);
	float lod_from = mix(mesh_reach * (1.0 - hand_over_share), mesh_reach * (1.0 + hand_over_share), phase);
	float lod_to = mix(impostor_reach * (1.0 - hand_over_share), impostor_reach * (1.0 + hand_over_share), phase);
	if (d < lod_from || d >= lod_to) {
		return;
	}
	// The size floor (TASK-253b): a shrub smaller than speck_min_angle grows to it and the scrub
	// keeps 1 / growth^2 of its shrubs (SpeckLook.size_floor, ShrubRules.speck_roll).
	vec2 grow = speck_size_floor(max(height, width), d, speck_min_angle, 2);
	if (veg_unit(veg_cell_hash(shrub_seed, cell, SHRUB_VALUE_SALT), SHRUB_PART_SPECK) >= grow.y) {
		return;
	}
	height *= grow.x;
	width *= grow.x;
	int source = kind_source[kind];
	vec4 size = source_sizes[source * SHRUB_VARIANTS + shrub_variant(cell)];
	float quad_width = width * size.w;
	vec3 centre = origin + vec3(0.0, 0.5 * height, 0.0);
	if (!scatter_sphere_in_view(centre, 0.75 * height + 0.5 * quad_width, vec3(0.0))) {
		return;
	}
	float dx = shrub_lattice_height(p + vec2(height_step, 0.0)) - ground;
	float dz = shrub_lattice_height(p + vec2(0.0, height_step)) - ground;
	mat3 data = mat3(vec3(quad_width, height, yaw), vec3(size.z, dx, dz), vec3(1.0, 0.0, 0.0));
	scatter_emit(0, data, origin, vec4(hue, value, float(kind), float(source)));
}

void main() {
	ivec2 cell;
	if (!scatter_cell(cell)) {
		return;
	}
	vec3 cam = scatter_camera.xyz;
	vec2 p = shrub_point(cell);
	if (impostor_pass) {
		impostor(cell, p, cam);
		return;
	}
	// Beyond the hand-over band on the ground plane already: no texture reads.
	if (distance(p, cam.xz) >= mesh_reach * (1.0 + hand_over_share)) {
		return;
	}
	float ground;
	int kind;
	float height;
	float width;
	float yaw;
	float hue;
	float value;
	float phase;
	if (!shrub_at(cell, p, ground, kind, height, width, yaw, hue, value, phase)) {
		return;
	}
	// The damage field (TASK-238): gone or charred by the shrub's own threshold.
	int damage_state = damage_item_at(p, cell);
	if (damage_state == DAMAGE_REMOVED) {
		return;
	}
	if (damage_state == DAMAGE_BURNT) {
		value *= DAMAGE_BURNT_VALUE;
	}
	vec3 origin = vec3(p.x, shrub_drawn_ground(p, ground) - sink, p.y);
	float lod_to = mix(mesh_reach * (1.0 - hand_over_share), mesh_reach * (1.0 + hand_over_share), phase);
	if (distance(origin, cam) >= lod_to) {
		return;
	}
	// The model may reach a little past its nominal size (wind, crown cards).
	if (!scatter_in_view(origin, height * 1.15, width * 0.65)) {
		return;
	}
	int list = kind_source[kind] * SHRUB_VARIANTS + shrub_variant(cell);
	vec2 size = model_sizes[list];
	float sx = width / max(size.x, 1.0e-6);
	float sy = height / max(size.y, 1.0e-6);
	scatter_emit(list, scatter_upright(yaw, sx, sy), origin, vec4(hue, value, float(kind), phase));
}
