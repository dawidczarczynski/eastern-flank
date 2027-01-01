shader_type spatial;
render_mode cull_disabled, specular_disabled;
// The GPU-placed near grass (TASK-217b, ADR 0033; GpuGrassField): crossed clump cards like
// grass.gdshader (same cards, wind, root darkening), but every clump is derived from its grid cell
// (grass_rules.gdshaderinc) in the vertex shader: a chunk is a MultiMesh of identity instances,
// one per cell, with one surface per card kind (this material is one of them, `mode`: 0 grass,
// 1 flowers, 2 reeds, 3 water lilies), so a cell's clump is drawn by the surface of its kind and
// collapsed by the others. The colour is the ground's (the terrain's grass layers, tinted by the
// satellite layer like the near ground) pulled towards the kind's colour. TASK-249: the core drops
// no clump by distance: over its ring's band (grass_ring, VegetationRing) each clump sinks and
// blends into the ground colour (none is left at `grass_reach`, where the terrain's own grass tone
// carries the ground), while the far band grows in over the same band. Without a RenderingDevice
// only: with one the core is compacted as well (grass_far_cells.glsl `core_band`). A second
// material set (far_band) draws the view-following far band on a coarser grid where there is no
// compute (the far band is otherwise compacted: grass_far_cells.glsl, grass_compacted.gdshader). A
// third set (reed_impostor, mode 2 only) draws the reed impostors: the lake reeds of the far grid
// as camera-facing cards of a solid reed belt beyond the lake reed band (lake_reeds_only: core grid
// and cards, reach following the view), thinning in where it thins out (grass_impostor_drawn)
// beyond the top of the picture; the core and the far band draw no lake reed.

#ifdef SCENE_LOOK
#define SHORE_NEAR_RIVER
// The reed belts of the battle look (TASK-317e): only the two reed bands are compiled with
// SCENE_LOOK.
#include "res://assets/shaders/scene_ground.gdshaderinc"
#include "res://assets/shaders/scene_reeds.gdshaderinc"
#endif
#include "res://assets/shaders/grass_card.gdshaderinc"

// First cell (x, z) and cell counts (x, z) of the chunk.
instance uniform vec4 cells;

// The draw range of the band (world units, from the camera) and the share where the thinning
// starts. The far band (TASK-224: coarser grid, `size_k` x wider tufts, drawn from the core's fade
// to `grass_reach`, which follows the view) knows the core's ring `core_reach` and where its own
// thinning starts (`far_fade_from` x grass_reach).
uniform float grass_reach = 1.0;
uniform float fade_from = 0.6;
uniform bool far_band = false;
uniform float core_reach = 1.0;
uniform float far_fade_from = 0.7;
uniform float size_k = 1.0;
// Horizontal widening of the card kind (the reeds' thicker stems and denser belt).
uniform float width_k = 1.0;
// The reed impostors (reed_impostor, grass_card.gdshaderinc) draw only cells in reed-depth water,
// cards facing the camera; `core_reach` is the core's ring and `far_fade_from` the core's
// thinning share, `fade_from` their own.
// The core and the far band leave the lake reeds (wet reed cells) to the two reed bands; the lake
// reed band (core grid and cards, reach following the view) draws only them.
uniform bool lake_reeds_off = false;
uniform bool lake_reeds_only = false;
void vertex() {
	height_k = 1.0 - UV.y;
	ivec2 cell;
	bool alive = veg_instance_cell(INSTANCE_ID, cells, cell);
	vec3 cam = MAIN_CAM_INV_VIEW_MATRIX[3].xyz;
	vec2 p = grass_point(cell);
	// Beyond the ring on the ground plane already: no texture reads.
	alive = alive && distance(p, cam.xz) < grass_reach;
	float ground = 0.0;
	int kind = 0;
	float height = 1.0;
	float scale = 1.0;
	float yaw = 0.0;
	float tint = 0.5;
	float dry = 0.0;
	float phase = 0.0;
	float fade = 0.0;
	vec3 flower_colour = vec3(1.0);
	float lift = 0.0;
	bool wet = false;
	if (alive && (reed_impostor || lake_reeds_only)) {
		// Water of reed depth only (one shore fetch) before the clump's work.
		float wd;
		float ws;
		float we;
		alive = shore_sample(p, wd, ws, we) && wd > -SHORE_MARSH_REED_ABOVE_M && wd < SHORE_REED_DEPTH_MAX_M;
#ifdef SCENE_LOOK
		alive = alive || scene_river_shore(shore_map, shore_rect, shore_texel, p).x < SCENE_RIVER_REED_LAND_M;
#endif
	}
	if (alive) {
		alive = grass_at(cell, p, ground, kind, height, scale, yaw, tint, dry, phase, fade, flower_colour, lift, wet);
	}
	bool lake_reed = wet && kind == GRASS_REED;
	alive = alive && !(lake_reeds_off && lake_reed) && (lake_reed || !lake_reeds_only);
	int kind_mode = kind == GRASS_FLOWER ? (far_band ? 0 : 1) : (kind == GRASS_REED ? 2 : (kind == GRASS_LILY ? 3 : 0));
	alive = alive && kind_mode == mode;
	// The damage field (TASK-238): per clump by its own threshold; burnt flowers and lilies go.
	int damage_state = alive ? damage_item_at(p, cell) : DAMAGE_INTACT;
	alive = alive && damage_state != DAMAGE_REMOVED && !(damage_state == DAMAGE_BURNT && (mode == 1 || mode == 3));
	if (damage_state == DAMAGE_BURNT) {
		height *= burnt_height;
	}
	vec3 origin = vec3(p.x, shrub_drawn_ground(p, ground) + lift, p.y);
	float blend = 0.0;
	float distance_m = 0.0;
	if (alive) {
		float d = distance(origin, cam);
		distance_m = d * metres_per_unit;
		if (reed_impostor) {
			alive = d < grass_reach && grass_impostor_drawn(d, core_reach, far_fade_from, grass_reach, fade_from, fade);
			// Facing the camera: the card's x axis (cos yaw, -sin yaw) across the view.
			vec2 to_cam = cam.xz - p;
			yaw = atan(to_cam.x, to_cam.y);
		} else if (lake_reeds_only) {
			alive = d < grass_reach && fade < grass_keep_share(d, grass_reach, grass_reach, fade_from, far_fade_from, false);
		} else {
			// The core sinks and blends into the ground over its ring's band, the far band grows in
			// over the same band (TASK-249); the far band thins out by roll at its own reach.
			alive = d < grass_reach && (!far_band || fade < grass_keep_share(d, core_reach, grass_reach, fade_from, far_fade_from, true));
			float k = grass_ring_k(distance_m, p, far_band);
			alive = alive && k > 0.0;
			height *= k;
			blend = far_band ? 0.0 : 1.0 - k;
		}
	}
	ground_blend = vec4(0.0);
	if (!alive) {
		VERTEX = vec3(0.0);
	} else {
		float c = cos(yaw);
		float s = sin(yaw);
		vec3 v = VERTEX * vec3(scale * size_k * width_k, scale * height, scale * size_k * width_k);
		// Basis(Vector3.UP, yaw) applied to the scaled vertex.
		vec3 world = origin + vec3(c * v.x + s * v.z, v.y, -s * v.x + c * v.z);
		if (mode != 3) {
			world += wind_offset(world, height_k, phase * 6.2831853);
		}
		VERTEX = world - NODE_POSITION_WORLD;
		COLOR = vec4(mode == 1 ? flower_colour : (mode == 3 ? vec3(1.0) : grass_colour(p, kind, tint, dry, wet)), 1.0);
		if (blend > 0.0) {
			ground_blend = vec4(grass_ground_colour(p, dry, distance_m), blend);
		}
		if (damage_state == DAMAGE_BURNT) {
			// a = 0 marks a charred clump: the fragment greys the card out.
			COLOR = vec4(burnt_color * mix(0.8, 1.2, tint), 0.0);
		}
	}
}
