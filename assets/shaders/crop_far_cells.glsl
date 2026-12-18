#[compute]
#version 450

// The crops' mid band, compacted on the GPU (TASK-251; CropFarBand, CompactedScatterLayer,
// GPU_SCATTER_PATTERNS section 3): one thread per cell of the band's 2 m grid (a square window
// around the camera) derives the cell's card exactly as CropFarRules.card does
// (crop_far_rules.gdshaderinc over crop_plant_rules.gdshaderinc: the parcel, a standing kind, the
// density roll, the near plants' row, the card on crop interior) and appends those within the band
// (grown in beyond the near ring's band start, before its far end) that touch the view (the frustum,
// no shadow: the band casts none) to the one list, drawn by crop_far.gdshader (which grows / sinks
// and blends them every frame). The instance transform carries the card as crop_cells.glsl's does a
// near segment. The GDScript reference: CropFarBand.band_card.

#include "res://assets/shaders/scatter_compute.gdshaderinc"
#include "res://assets/shaders/building_mask.gdshaderinc"
// The building mask (TASK-195b): linear window layout; edit this line after changing the include.

// The spatial shaders' built-in constant (crop_parcel_at).
#define PI 3.1415926535897932384626433833

// CropFarBand.compute_block() (Std430Block; tests/unit/test_crop_far_band.gd checks the text).
layout(set = 0, binding = 3, std430) restrict readonly buffer CropFarRules {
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
	float crop_cell;
	float crop_segment_m;
	float crop_border_m;
	vec4 crop_ring;
	float crop_jitter;
	float crop_height_var;
	float crop_track_m;
	float crop_gauge_m;
	float crop_spacing[10];
	float crop_mesh[10];
	vec2 crop_height_m[10];
	float crop_keep[10];
	float crop_tram[10];
	float crop_margin;
	float crop_far_cell;
	vec4 crop_far;
	vec2 crop_far_card;
};

layout(set = 0, binding = 4) uniform sampler2D habitat;
layout(set = 0, binding = 5) uniform sampler2D forest_edge;
layout(set = 0, binding = 6) uniform sampler2D parcels;
layout(set = 0, binding = 7) uniform sampler2D heights;
layout(set = 0, binding = 8) uniform sampler2D shore_map;
layout(set = 0, binding = 9) uniform sampler2D near_heights;
layout(set = 0, binding = 10) uniform sampler2D damage_map;

// Godot resolves no nested include in a .glsl: the includes of crop_far_rules, in order.
#include "res://assets/shaders/forest_hash.gdshaderinc"
#include "res://assets/shaders/vegetation_hash.gdshaderinc"
#include "res://assets/shaders/damage_field.gdshaderinc"
#include "res://assets/shaders/near_height.gdshaderinc"
#include "res://assets/shaders/shrub_rules.gdshaderinc"
#include "res://assets/shaders/crop_plant_rules.gdshaderinc"
#include "res://assets/shaders/vegetation_ring.gdshaderinc"
#include "res://assets/shaders/crop_far_rules.gdshaderinc"

void main() {
	ivec2 cell;
	if (!scatter_cell(cell)) {
		return;
	}
	vec3 cam = scatter_camera.xyz;
	float far_m = crop_far.x;
	// The near ring's band start (its noise included): nearer, a card has no height.
	float near_m = crop_ring.x - crop_ring.z;
	vec2 centre = (vec2(cell) + 0.5) * crop_far_cell;
	// Beyond the band on the ground plane already: no texture reads.
	if (distance(centre, cam.xz) * metres_per_unit >= far_m) {
		return;
	}
	CropSegment s;
	if (!crop_far_card_at(cell, s)) {
		return;
	}
	vec2 p = s.position / metres_per_unit;
	float ground = shrub_drawn_ground(p, shrub_lattice_height(p));
	vec3 origin = vec3(p.x, ground, p.y);
	float distance_m = distance(origin, cam) * metres_per_unit;
	if (distance_m >= far_m || distance_m <= near_m || crop_far_height(distance_m, s.position) <= 0.0) {
		return;
	}
	// The card's bounding sphere: its cards (the lean and the canopy across) and the wind.
	float tall = s.height / metres_per_unit;
	vec2 half_size = 0.5 * crop_far_card / metres_per_unit;
	vec3 centre_3d = origin + vec3(0.0, 0.5 * tall, 0.0);
	float radius = length(vec3(half_size.x, 0.5 * tall, max(half_size.y, 0.5 * tall))) + crop_margin;
	if (!scatter_sphere_in_view(centre_3d, radius, vec3(0.0))) {
		return;
	}
	mat3 m = mat3(
			vec3(s.dir, s.height),
			vec3(s.lean, s.mirror ? 1.0 : 0.0, float(s.kind)),
			vec3(s.tint, s.phase, s.pid));
	scatter_emit(0, m, origin, vec4(0.0));
}
