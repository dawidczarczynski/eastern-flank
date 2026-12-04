shader_type spatial;
render_mode world_vertex_coords, cull_disabled, specular_disabled;
// The far grass band, compacted (TASK-244; GpuGrassField with a RenderingDevice): the tufts
// grass_far_cells.glsl appended (the clumps of the far grid that stand, are in range and in view),
// one MultiMesh per card kind (`mode`: 0 grass, 2 reeds, 3 water lilies). Every instance is a
// tuft with its transform (yaw, size, height; the origin stands on the drawn ground) and
// INSTANCE_CUSTOM: r the tint roll, g the dry share, b the kind (+ BURNT_FLAG for a charred
// clump), a the wind phase; an unused slot has a zero basis and collapses before any work. The
// colour, the card and the light are grass_gpu.gdshader's (grass_card.gdshaderinc).

#include "res://assets/shaders/grass_card.gdshaderinc"

// Added to the kind in INSTANCE_CUSTOM.b of a charred clump (grass_far_cells.glsl BURNT_FLAG).
const float BURNT_FLAG = 8.0;

void vertex() {
	height_k = 1.0 - UV.y;
	if (dot(MODEL_MATRIX[0].xyz, MODEL_MATRIX[0].xyz) < 1.0e-12) {
		VERTEX = vec3(0.0);
	} else {
		float code = INSTANCE_CUSTOM.b + 0.5;
		bool burnt = code >= BURNT_FLAG;
		int kind = int(code - (burnt ? BURNT_FLAG : 0.0));
		// world_vertex_coords: VERTEX is the world position (the instance transform applied).
		if (mode != 3) {
			VERTEX += wind_offset(VERTEX, height_k, INSTANCE_CUSTOM.a * 6.2831853);
		}
		vec2 p = MODEL_MATRIX[3].xz;
		COLOR = vec4(mode == 3 ? vec3(1.0) : grass_colour(p, kind, INSTANCE_CUSTOM.r, INSTANCE_CUSTOM.g, false), 1.0);
		if (burnt) {
			// a = 0 marks a charred clump: the fragment greys the card out.
			COLOR = vec4(burnt_color * mix(0.8, 1.2, INSTANCE_CUSTOM.r), 0.0);
		}
	}
}
