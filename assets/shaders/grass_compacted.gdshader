shader_type spatial;
render_mode world_vertex_coords, cull_disabled, specular_disabled;
// The grass bands, compacted (TASK-244, TASK-249; GpuGrassField with a RenderingDevice): the
// clumps grass_far_cells.glsl appended (those of the band's grid that stand, are in range and in
// view), one MultiMesh per card kind (`mode`: 0 grass, 1 flowers (the core only), 2 reeds, 3 water
// lilies). Every instance is a clump with its transform (yaw, size, full height; the origin stands
// on the drawn ground) and INSTANCE_CUSTOM: r the tint roll, g the dry share, b the kind
// (+ BURNT_FLAG for a charred clump), a the wind phase; a core flower carries its colour in rgb
// instead. An unused slot has a zero basis and collapses before any work. The ring's edge follows
// the camera every frame: the core (far_band false) sinks and blends into the ground colour over
// its ring's band, the far band grows in over it (grass_ring_k). The colour, the card and the light
// are grass_gpu.gdshader's (grass_card.gdshaderinc).

#include "res://assets/shaders/grass_card.gdshaderinc"

// Added to the kind in INSTANCE_CUSTOM.b of a charred clump (grass_far_cells.glsl BURNT_FLAG).
const float BURNT_FLAG = 8.0;

// The far band (a tuft grows in over the core's ring) or the core (a clump sinks over it).
uniform bool far_band = false;

void vertex() {
	height_k = 1.0 - UV.y;
	ground_blend = vec4(0.0);
	if (dot(MODEL_MATRIX[0].xyz, MODEL_MATRIX[0].xyz) < 1.0e-12) {
		VERTEX = vec3(0.0);
	} else {
		vec3 origin = MODEL_MATRIX[3].xyz;
		vec3 cam = MAIN_CAM_INV_VIEW_MATRIX[3].xyz;
		float distance_m = distance(origin, cam) * metres_per_unit;
		float k = grass_ring_k(distance_m, origin.xz, far_band);
		if (k <= 0.0) {
			VERTEX = vec3(0.0);
		} else {
			bool flower = mode == 1;
			float code = INSTANCE_CUSTOM.b + 0.5;
			bool burnt = !flower && code >= BURNT_FLAG;
			int kind = flower ? GRASS_FLOWER : int(code - (burnt ? BURNT_FLAG : 0.0));
			// world_vertex_coords: VERTEX is the world position (the instance transform applied);
			// the ring sinks it towards the ground.
			VERTEX.y = origin.y + (VERTEX.y - origin.y) * k;
			if (mode != 3) {
				VERTEX += wind_offset(VERTEX, height_k, INSTANCE_CUSTOM.a * 6.2831853);
			}
			vec2 p = origin.xz;
			vec3 colour = vec3(1.0);
			if (flower) {
				colour = INSTANCE_CUSTOM.rgb;
			} else if (mode != 3) {
				colour = grass_colour(p, kind, INSTANCE_CUSTOM.r, INSTANCE_CUSTOM.g, false);
			}
			COLOR = vec4(colour, 1.0);
			if (burnt) {
				// a = 0 marks a charred clump: the fragment greys the card out.
				COLOR = vec4(burnt_color * mix(0.8, 1.2, INSTANCE_CUSTOM.r), 0.0);
			}
			if (!far_band && k < 1.0) {
				float dry = flower ? 0.0 : INSTANCE_CUSTOM.g;
				ground_blend = vec4(grass_ground_colour(p, dry, distance_m), 1.0 - k);
			}
		}
	}
}
