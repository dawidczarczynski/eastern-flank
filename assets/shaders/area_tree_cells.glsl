#[compute]
#version 450

// The scattered trees of the real-scale countryside (TASK-275k; AreaTreeField): the open-land
// trees, the planned trees of the forest and the young trees along its outline, a pure function of
// their grid cell (area_trees.gdshaderinc, the twin of AreaTreeRules). Two passes of one shader:
// - the full trees: a source of the forest's full-tree layer (CompactedScatterLayer.add_source,
//   ADR 0041), run in the same pass. One thread per cell of a square window around the camera
//   appends a tree inside its own point of the band around the forest's range to the forest's list
//   of its model (species x variant), beyond its point of the lite band to its species' lite list
//   - the forest_cells.glsl hand-over, judged by the distance of the impostor's base, so exactly one
//   of the full tree and the impostor draws it. The GDScript reference:
//   AreaTreeField.full_trees_around.
// - the impostors (impostor_pass; AreaTreeField's own layer, one list of quads drawn by
//   tree_line_impostor.gdshader): every tree from its own point of the band around the forest's
//   range (full_cap) to its point of the band around its far end (the canopy shell's start on the
//   forest, the vanish range elsewhere, at most far_reach), in view.
// Godot imports a .glsl again only when its own text changes, not an include's: after a change of
// area_trees.gdshaderinc, touch this header (last: the edge test's keep-off neighbours).

#include "res://assets/shaders/scatter_compute.gdshaderinc"
#include "res://assets/shaders/building_mask.gdshaderinc"
// The building mask (TASK-195b): linear window layout; edit this line after changing the include.

// The forest's lists (forest_cells.glsl): MODELS near lists, then one lite list per species.
const int MODELS = 15;
const int LITE_FIRST = MODELS;
const int SPECIES = 5;

// AreaTreeField.BLOCK_FIELDS (Std430Block; tests/unit/test_area_trees.gd checks the text).
layout(set = 0, binding = 3, std430) restrict readonly buffer AreaTreeBlock {
	uint area_seed;
	float area_spacing;
	vec4 area_shares;
	vec4 mask_area;
	float mask_per_unit;
	bool use_parcels;
	vec2 parcel_origin_m;
	float parcel_metres_per_pixel;
	float metres_per_unit;
	vec2 height_origin;
	float height_step;
	ivec2 height_cells;
	float water_surface;
	bool use_near;
	vec2 near_origin;
	float near_step;
	float damage_on;
	vec4 damage_rect;
	float damage_depth_max;
	float full_cap;
	float band_share;
	float lite_from;
	float sink;
	float tree_sink;
	float top;
	vec2 tree_scales[15];
	vec2 tree_lite_scales[15];
	bool impostor_pass;
	float far_reach;
	float far_open[5];
	float far_canopy[5];
	vec4 tree_sizes[15];
};

layout(set = 0, binding = 4) uniform sampler2D habitat;
layout(set = 0, binding = 5) uniform sampler2D forest_edge;
layout(set = 0, binding = 6) uniform sampler2D parcels;
layout(set = 0, binding = 7) uniform sampler2D heights;
layout(set = 0, binding = 8) uniform sampler2D near_heights;
layout(set = 0, binding = 9) uniform sampler2D damage_map;

// Godot resolves no nested include in a .glsl: the includes' own includes, in order.
#include "res://assets/shaders/forest_hash.gdshaderinc"
#include "res://assets/shaders/vegetation_hash.gdshaderinc"
#include "res://assets/shaders/damage_field.gdshaderinc"
#include "res://assets/shaders/near_height.gdshaderinc"
#include "res://assets/shaders/area_trees.gdshaderinc"

// The impostor pass: one quad of tree_line_impostor.gdshader per tree in its band and in view:
// basis column x (quad width, quad height, yaw), y (atlas row, the lattice's rise over one height
// step in x and z), z (phase, species + 8 when burnt); custom (hue shift, value, saturation, 0).
void impostor(ivec2 cell, vec2 p, vec3 cam) {
	float band = band_share;
	if (distance(p, cam.xz) >= far_reach * (1.0 + band)) {
		return;
	}
	float ground;
	int kind;
	int species;
	int variant;
	float size;
	float height;
	float yaw;
	vec4 custom;
	if (!area_tree_at(cell, p, ground, kind, species, variant, size, height, yaw, custom)) {
		return;
	}
	float phase = custom.w;
	vec3 origin = vec3(p.x, ground - sink, p.y);
	float camera_distance = distance(origin, cam);
	// tree_impostor_view.gdshaderinc impostor_in_band (the full trees' end is full_cap); the far end
	// is the canopy shell's start on the forest, else where the tree is under the vanish angle.
	float far_end = min(kind == AREA_OPEN ? far_open[species] : far_canopy[species], far_reach);
	float lod_from = mix(full_cap * (1.0 - band), full_cap * (1.0 + band), phase);
	float lod_to = mix(far_end * (1.0 - band), far_end * (1.0 + band), phase);
	if (camera_distance < lod_from || camera_distance >= lod_to) {
		return;
	}
	int damage_state = damage_item_at(p, cell);
	if (damage_state == DAMAGE_REMOVED) {
		return;
	}
	vec4 shape = tree_sizes[species * AREA_VARIANTS + variant];
	float quad_width = shape.x * size;
	float quad_height = shape.y * height;
	if (!scatter_in_view(origin, quad_height, quad_width * 0.5)) {
		return;
	}
	float rise_x = area_lattice(p + vec2(height_step, 0.0)) - ground;
	float rise_z = area_lattice(p + vec2(0.0, height_step)) - ground;
	float code = float(species) + (damage_state == DAMAGE_BURNT ? 8.0 : 0.0);
	mat3 m = mat3(
		vec3(quad_width, quad_height, yaw), vec3(shape.z, rise_x, rise_z), vec3(phase, code, 0.0)
	);
	scatter_emit(0, m, origin, vec4(custom.xyz, 0.0));
}

void main() {
	ivec2 cell;
	if (!scatter_cell(cell)) {
		return;
	}
	vec3 cam = scatter_camera.xyz;
	vec2 p = area_point(cell);
	if (impostor_pass) {
		impostor(cell, p, cam);
		return;
	}
	float band = band_share;
	// Beyond the full band on the ground plane already: no texture reads.
	if (distance(p, cam.xz) >= full_cap * (1.0 + band)) {
		return;
	}
	float ground;
	int kind;
	int species;
	int variant;
	float size;
	float height;
	float yaw;
	vec4 custom;
	if (!area_tree_at(cell, p, ground, kind, species, variant, size, height, yaw, custom)) {
		return;
	}
	float phase = custom.w;
	// The hand-over to the impostors (forest_cells.glsl, impostor_in_band): this tree up to its own
	// point of the band, by the distance of the impostor's base.
	float lod_to = mix(full_cap * (1.0 - band), full_cap * (1.0 + band), phase);
	float judged = distance(vec3(p.x, ground - sink, p.y), cam);
	if (judged >= lod_to) {
		return;
	}
	bool lite = judged >= mix(lite_from * (1.0 - band), lite_from * (1.0 + band), phase);
	// The damage field (TASK-238): felled or charred by the tree's own threshold.
	int damage_state = damage_item_at(p, cell);
	if (damage_state == DAMAGE_REMOVED) {
		return;
	}
	vec3 origin = vec3(p.x, near_drawn_ground(p, ground) - tree_sink, p.y);
	// Out of the picture and its shadow too (the tallest tree's bounds).
	if (!scatter_in_view(origin, top, top * 0.5)) {
		return;
	}
	int model = species * AREA_VARIANTS + variant;
	vec2 scale = lite ? tree_lite_scales[model] : tree_scales[model];
	if (damage_state == DAMAGE_BURNT) {
		custom.y *= DAMAGE_BURNT_VALUE;
		custom.z *= 0.25;
	}
	scatter_emit(
		lite ? LITE_FIRST + species : model, scatter_upright(yaw, size * scale.x, height * scale.y),
		origin, custom
	);
}
