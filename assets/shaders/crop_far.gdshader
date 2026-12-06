shader_type spatial;
render_mode world_vertex_coords, cull_disabled, specular_disabled;
// The crops' mid band (TASK-251; CropFarBand): the coarse card groups crop_far_cells.glsl appended
// (those on a standing crop within the band that touch the view), one MultiMesh of CropStripMesh.
// The instance transform carries the card as crop_compacted.gdshader's does a near segment: the
// origin is the card's centre on the drawn ground (world units), basis column 0 its row direction
// (x, z) and full height (metres), column 1 the lean (+-1), the mirror flag and the kind, column 2
// the tint and wind phase rolls and the parcel id (0..1). An unused slot has a zero basis and
// collapses. The band's factors follow the camera every frame: the card grows in while the near
// plants sink and sinks / blends into the terrain colour at the band's far end
// (crop_far_rules.gdshaderinc); the cards, colours and light are crop_card.gdshaderinc's, sized by
// crop_far_card.

#include "res://assets/shaders/crop_plant_rules.gdshaderinc"
#include "res://assets/shaders/crop_card.gdshaderinc"
#include "res://assets/shaders/crop_far_rules.gdshaderinc"

void vertex() {
	vec3 dir_height = MODEL_MATRIX[0].xyz;
	bool alive = dot(dir_height, dir_height) > 1.0e-12;
	CropCard c;
	if (alive) {
		vec3 flags = MODEL_MATRIX[1].xyz;
		vec3 rolls = MODEL_MATRIX[2].xyz;
		vec3 origin = MODEL_MATRIX[3].xyz;
		int kind = int(flags.z + 0.5);
		vec2 dir = dir_height.xy;
		vec2 normal = vec2(-dir.y, dir.x);
		vec2 position = origin.xz * metres_per_unit;
		float card_id = UV2.x;
		// CropStripMesh's vertex from its UV: x along, y up (the strips), z across (the canopy).
		vec3 v = card_id < 1.5 ? vec3(UV.x - 0.5, 1.0 - UV.y, 0.0) : vec3(UV.x - 0.5, 0.0, UV.y - 0.5);
		vec3 cam = MAIN_CAM_INV_VIEW_MATRIX[3].xyz;
		float distance_m = distance(origin, cam) * metres_per_unit;
		float k = crop_far_height(distance_m, position);
		alive = crop_card(
				v, UV, card_id, kind, position, dir, normal, dir_height.z * k, flags.x,
				flags.y > 0.5, rolls.x, rolls.y, rolls.z, origin.y, crop_far_blend(distance_m, position),
				crop_far_card.x, crop_far_card.y, c);
	}
	if (alive) {
		VERTEX = c.world;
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
