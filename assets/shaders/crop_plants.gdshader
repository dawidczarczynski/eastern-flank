shader_type spatial;
render_mode cull_disabled, specular_disabled;
// The GPU-placed standing crops (TASK-217d, ADR 0033; CropPlantField, variant B of
// docs/design/crop_plants.html), vertex-derived: the fallback without a RenderingDevice (with one,
// crop_cells.glsl + crop_compacted.gdshader draw only the segments in view, TASK-249). Every row
// segment is derived from its grid cell (crop_plant_rules.gdshaderinc) in the vertex shader: a
// chunk is a MultiMesh of identity instances, two per cell, whose mesh is CropStripMesh; a cell
// that holds no segment collapses to a point. The cards, the colours and the ring's sink / blend
// band are crop_card.gdshaderinc's.

#include "res://assets/shaders/crop_plant_rules.gdshaderinc"
#include "res://assets/shaders/crop_card.gdshaderinc"

// First cell (x, z) and cell counts (x, z) of the chunk.
instance uniform vec4 cells;

void vertex() {
	ivec2 cell;
	// Two instances per cell (CROP_SLOTS): the first and the second segment whose centre lies in it.
	int slot = INSTANCE_ID % CROP_SLOTS;
	bool alive = veg_instance_cell(INSTANCE_ID / CROP_SLOTS, cells, cell);
	vec3 cam = MAIN_CAM_INV_VIEW_MATRIX[3].xyz;
	vec2 centre = (vec2(cell) + 0.5) * crop_cell;
	// Beyond the ring and its noise on the ground plane already: no texture reads.
	alive = alive && distance(centre, cam.xz) * metres_per_unit < crop_ring.y + crop_ring.z;
	CropSegment s;
	if (alive) {
		alive = crop_segment(cell, slot, s);
	}
	CropCard c;
	if (alive) {
		vec2 p = s.position / metres_per_unit;
		float ground = shrub_drawn_ground(p, shrub_lattice_height(p));
		float distance_m = distance(vec3(p.x, ground, p.y), cam) * metres_per_unit;
		float k = veg_ring_height(shrub_seed, distance_m, s.position, crop_ring);
		alive = crop_card(
				VERTEX, UV, UV2.x, s.kind, s.position, s.dir, s.normal, s.height * k, s.lean,
				s.mirror, s.tint, s.phase, s.pid, ground, 1.0 - k, crop_segment_m,
				crop_spacing[s.kind] * crop_canopy_width, c);
	}
	if (alive) {
		VERTEX = c.world - NODE_POSITION_WORLD;
		COLOR = vec4(c.head, 1.0);
		atlas_uv = c.atlas_uv;
		height_k = c.height_k;
		stem_colour = c.stem;
		ground_blend = c.ground_blend;
	} else {
		VERTEX = vec3(0.0);
		atlas_uv = vec2(0.0);
		stem_colour = vec3(0.0);
		height_k = 0.0;
		ground_blend = vec4(0.0);
	}
}
