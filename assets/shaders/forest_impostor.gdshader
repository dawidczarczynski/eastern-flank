shader_type spatial;
render_mode world_vertex_coords, cull_disabled, specular_disabled;
// The GPU-placed impostors of the real-scale forest (TASK-189, ADR 0027). A chunk is a MultiMesh of
// the TreeImpostors quad with one instance per fill grid cell and no per-instance data: the cell
// comes from INSTANCE_ID and the chunk's `cells` (instance uniform), and everything else from the
// same formulas as ForestFill.cell_tree (forest_hash.gdshaderinc) and the map textures ForestFill /
// ForestField bind once per map – the stand mask (ForestMaskSource), the parcels, the drawn
// lattice heights. A cell that holds no tree (or whose tree is outside the impostor
// bands, or burnt) collapses to a point. The picture and its lighting (TASK-191: lit by the
// scene, normals turned with the lattice slope): tree_impostor_view.gdshaderinc.

#include "res://assets/shaders/forest_cell.gdshaderinc"
#include "res://assets/shaders/tree_impostor_view.gdshaderinc"
#include "res://assets/shaders/cloud_shadow.gdshaderinc"
#include "res://assets/shaders/far_shadow.gdshaderinc"
#include "res://assets/shaders/damage_field.gdshaderinc"
#define SHADOW_CASTER_LAYER shadow_caster_forest_impostors
#include "res://assets/shaders/shadow_caster.gdshaderinc"

// TreeSpecies.all(): pine, spruce (conifers), birch, oak, alder.
const int FOREST_SPECIES = 5;

// First cell (x, z) and cell counts (x, z) of the chunk.
instance uniform vec4 cells;

// Set by ForestField._setup_impostors (the fill and lattice uniforms: forest_cell.gdshaderinc).

// The impostor base sits this far below the lattice height.
uniform float sink;
// Per species: (full range centre, impostor range centre); per species x variant: (quad width per
// unit of tree scale, height per unit of height scale, atlas row); linear leaf colour per species.
uniform vec2 species_ranges[FOREST_SPECIES];
uniform vec3 variant_sizes[FOREST_SPECIES * FOREST_VARIANTS];
uniform vec3 leaf_colors[FOREST_SPECIES];
// Camera distances outside every species' bands (nearest start, farthest end): skipped early.
uniform vec2 cull;
// Beyond this camera distance every other cell (a checkerboard) is left out, each tree at its own
// point of the band, and the rest widen to thin_widen (far trees are a few pixels: half the
// vertex and fill work, the same look).
uniform float thin_from;
uniform float thin_widen;
// Felled or charred trees come from the damage field (TASK-238, damage_field.gdshaderinc).

vec3 rgb_to_hsv(vec3 c) {
	vec4 k = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
	vec4 p = mix(vec4(c.bg, k.wz), vec4(c.gb, k.xy), step(c.b, c.g));
	vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
	float d = q.x - min(q.w, q.y);
	return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + 1.0e-10)), d / (q.x + 1.0e-10), q.x);
}

vec3 hsv_to_rgb(vec3 c) {
	vec3 p = abs(fract(c.xxx + vec3(1.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0);
	return c.z * mix(vec3(1.0), clamp(p - 1.0, 0.0, 1.0), c.y);
}

// TreeImpostors.tint: the species colour shifted by the tree's variation, over the unshifted one.
vec3 tree_tint(vec3 leaf, float hue, float value, float saturation) {
	vec3 hsv = rgb_to_hsv(leaf);
	vec3 shifted = hsv_to_rgb(
		vec3(fract(hsv.x - hue), clamp(hsv.y * saturation, 0.0, 1.0), hsv.z * value)
	);
	return clamp(shifted / max(leaf, vec3(0.02)), vec3(0.4), vec3(1.8));
}

void vertex() {
	int nx = max(int(cells.z), 1);
	ivec2 cell = ivec2(int(cells.x) + INSTANCE_ID % nx, int(cells.y) + INSTANCE_ID / nx);
	vec3 cam = MAIN_CAM_INV_VIEW_MATRIX[3].xyz;
	uint point_hash = forest_tile_seed(forest_seed, cell, FOREST_POINT_SALT);
	vec2 p = forest_point(point_hash, cell, spacing);
	bool alive = INSTANCE_ID < nx * int(cells.w);
	alive = alive && p.x >= fill_area.x && p.y >= fill_area.y && p.x < fill_area.z && p.y < fill_area.w;
	float ground = 0.0;
	vec3 origin = vec3(p.x, 0.0, p.y);
	float camera_distance = 0.0;
	// Farther than every band already on the ground plane: no height lookups.
	alive = alive && distance(p, cam.xz) < cull.y;
	if (alive) {
		ground = lattice_height(p);
		origin.y = ground - sink;
		camera_distance = distance(origin, cam);
		// The full trees' range cap (the view's far edge) starts the impostors nearer than any
		// species' full band.
		float near_cull = min(min(cull.x, full_reach), full_cap * (1.0 - band_share));
		alive = camera_distance >= near_cull && camera_distance < cull.y && ground >= min_ground;
		// A shadow cascade this tree's shadow cannot reach, or beyond the layer's reach (TASK-241).
		alive = alive
			&& !shadow_caster_skipped(origin, 0.5, MAIN_CAM_INV_VIEW_MATRIX, INV_VIEW_MATRIX, PROJECTION_MATRIX);
	}
	float thin_phase = float((point_hash * FOREST_UNIT_MULTIPLIER) >> 24u) / 256.0;
	float thin_at = thin_from * mix(1.0 - band_share, 1.0 + band_share, thin_phase);
	if (((cell.x + cell.y) & 1) != 0 && camera_distance >= thin_at) {
		alive = false;
	}
	if (alive) {
		alive = stands(p);
	}
	// The damage field (TASK-238): felled or charred by the tree's own threshold.
	int damage_state = alive ? damage_item_at(p, cell) : DAMAGE_INTACT;
	alive = alive && damage_state != DAMAGE_REMOVED;
	tint = vec3(1.0);
	row = 0.0;
	view_position = 0.0;
	cut = 0.0;
	basis_x = vec3(1.0, 0.0, 0.0);
	basis_y = vec3(0.0, 1.0, 0.0);
	basis_z = vec3(0.0, 0.0, 1.0);
	VERTEX = origin;
	if (alive) {
		uint values_hash = forest_tile_seed(forest_seed, cell, FOREST_VALUE_SALT);
		float s = FOREST_SCALE_MIN + FOREST_SCALE_RANGE * float(values_hash & 1023u) / 1024.0;
		float k = float((values_hash >> 10u) & 1023u) / 1024.0;
		float conifer_roll = float((values_hash >> 20u) & 1023u) / 1024.0;
		// The forest edge mantle (TASK-253c, ForestFill.cell_tree).
		float mantle = mantle_weight(p);
		s *= mix(1.0, mantle_b.z, mantle);
		bool conifer = conifer_roll < (ground > high_ground ? conifer_chance.x : conifer_chance.y) * (1.0 - mantle * mantle_b.w);
		uint h = forest_tile_seed(forest_seed, cell, FOREST_PICK_SALT);
		float roll = forest_unit(h, FOREST_PART_SPECIES);
		int species;
		if (conifer) {
			species = roll < shares.x ? 0 : 1;
		} else {
			float bonus = mantle * mantle_c.x;
			species = roll < shares.y + bonus ? 2 : (roll < shares.z + bonus ? 3 : 4);
		}
		int variant = min(int(forest_unit(h, FOREST_PART_VARIANT) * float(FOREST_VARIANTS)), FOREST_VARIANTS - 1);
		float hue = (forest_unit(h, FOREST_PART_HUE) * 2.0 - 1.0) * FOREST_HUE_SHIFT;
		if (!conifer && forest_unit(h, FOREST_PART_AUTUMN) < autumn_share) {
			hue = mix(FOREST_AUTUMN_HUE_MIN, FOREST_AUTUMN_HUE_MAX, forest_unit(h, FOREST_PART_AUTUMN_HUE));
		}
		float value = mix(FOREST_VALUE_MIN, FOREST_VALUE_MAX, forest_unit(h, FOREST_PART_VALUE));
		value *= mix(1.0, mantle_b.x, mantle);
		hue += mantle * mantle_b.y;
		float saturation = mix(
			FOREST_SATURATION_MIN, FOREST_SATURATION_MAX, forest_unit(h, FOREST_PART_SATURATION)
		);
		float phase = forest_unit(h, FOREST_PART_PHASE);
		vec2 ranges = species_ranges[species];
		if (impostor_in_band(camera_distance, ranges.x, ranges.y, phase)) {
			vec3 size = variant_sizes[species * FOREST_VARIANTS + variant];
			float height_scale = s * (0.9 + k * 0.3);
			row = size.z;
			// The sun's shadow pass (orthographic) needs the card and its coverage only (TASK-241):
			// no colour, picture basis or slope lookups.
			bool shadow_pass = PROJECTION_MATRIX[3][3] > 0.5;
			if (!shadow_pass) {
				tint = tree_tint(leaf_colors[species], hue, value, saturation);
				if (damage_state == DAMAGE_BURNT) {
					// Charred: below tree_tint's floor, almost grey.
					tint = mix(vec3(dot(tint, vec3(0.333))), tint, 0.25) * DAMAGE_BURNT_VALUE * 2.0;
				}
			}
			float view;
			float widen = mix(
				1.0,
				thin_widen,
				smoothstep(thin_from * (1.0 - band_share), thin_from * (1.0 + band_share), camera_distance)
			);
			vec3 face = impostor_facing(origin, MAIN_CAM_INV_VIEW_MATRIX, INV_VIEW_MATRIX);
			VERTEX = impostor_corner(
				origin, face, size.x * s * widen, size.y * height_scale, k * 6.0, UV, view
			);
			view_position = view;
			cut = tree_cutaway(origin, size.y * height_scale, MAIN_CAM_INV_VIEW_MATRIX, INV_VIEW_MATRIX, PROJECTION_MATRIX);
			if (cut >= 1.0) {
				VERTEX = origin;
			}
			if (!shadow_pass) {
				// The lattice slope under the tree turns its picture's normals (slope_share).
				float dx = lattice_height(p + vec2(height_step, 0.0)) - ground;
				float dz = lattice_height(p + vec2(0.0, height_step)) - ground;
				vec3 ground_normal = normalize(vec3(-dx, height_step, -dz));
				vec3 bx;
				vec3 by;
				vec3 bz;
				impostor_basis(origin, cam, ground_normal, bx, by, bz);
				basis_x = bx;
				basis_y = by;
				basis_z = bz;
				NORMAL = bz;
			}
		}
	}
}

void fragment() {
	if (PROJECTION_MATRIX[3][3] > 0.5) {
		// The sun's shadow pass (orthographic): the card's coverage only (TASK-241).
		if (impostor_coverage(UV) < 0.5) {
			discard;
		}
	} else {
		vec4 color = impostor_color(UV);
		if (color.a < 0.5 || tree_cutaway_hides(cut, FRAGCOORD.xy, TIME)) {
			discard;
		}
		vec3 world = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		vec3 albedo = color.rgb * cloud_shadow_factor(world.xz);
		vec3 normal = normalize((VIEW_MATRIX * vec4(impostor_world_normal(UV), 0.0)).xyz);
		vec3 backlight = color.rgb * backlight_strength;
		ALBEDO = albedo;
		NORMAL = normal;
		ROUGHNESS = 0.85;
		BACKLIGHT = backlight;
		SPECULAR = scene_leaf_specular;
		// Baked far sun shadow beyond the real cascades (TASK-234, far_shadow.gdshaderinc).
		vec3 far_receiver = world + vec3(0.0, far_shadow_canopy_rise, 0.0);
		float far_amount = far_shadow_amount(far_receiver, -VERTEX.z);
		EMISSION = far_shadow_emission(far_amount, albedo, normal, VIEW, VIEW_MATRIX, 0.85, backlight);
	}
}
