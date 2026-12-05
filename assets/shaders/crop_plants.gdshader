shader_type spatial;
render_mode cull_disabled, specular_disabled;
// The GPU-placed standing crops (TASK-217d, ADR 0033; CropPlantField, variant B of
// docs/design/crop_plants.html): every row segment is derived from its grid cell
// (crop_plant_rules.gdshaderinc) in the vertex shader. A chunk is a MultiMesh of identity
// instances, one per cell, whose mesh is CropStripMesh (three quads: a vertical strip card, the
// same card leaned 70 degrees across the row, and a thin canopy card at ear height); a cell that
// holds no segment collapses to a point. The alpha-tested atlas (CropTexture) holds the shading
// (red), the head mask (green) and the cut-out (alpha); heads take the crop colour (CropKind
// colour, harvest tone on the same parcels as the terrain shader's rows), stems its furrow colour.
// The plants thin out by a per-segment roll from crop_fade_from x crop_range_m to none there,
// where the terrain shader's rows carry the parcel.

#include "res://assets/shaders/crop_plant_rules.gdshaderinc"
#include "res://assets/shaders/wind.gdshaderinc"
#include "res://assets/shaders/cloud_shadow.gdshaderinc"
#include "res://assets/shaders/parcel_variation.gdshaderinc"

// First cell (x, z) and cell counts (x, z) of the chunk.
instance uniform vec4 cells;

uniform sampler2D card : filter_linear_mipmap, repeat_disable;
// Per FieldParcels.Kind: the head and stem colours (linear), the harvest-state colour, the atlas
// row (CropKind.PlantTexture).
uniform vec3 crop_head[10];
uniform vec3 crop_stem[10];
uniform vec3 crop_harvest[10];
uniform float crop_style[10];
// The terrain shader's per-parcel look (LookPreset.fields(); the tone / saturation shift and the
// soil patches of parcel_variation.gdshaderinc, CropLook.bind_variation).
uniform float harvest_share = 0.3;
uniform float crop_saturation = 1.2;
// Card shape: the lean of the slanted card (across per height), the canopy's height (share of the
// plant height) and width (over the row spacing), the atlas size in cells.
uniform float crop_lean = 0.364;
uniform float crop_canopy_height = 0.92;
uniform float crop_canopy_width = 1.7;
uniform float root_darkening = 0.55;
// Camera distance limit (metres) beyond which a cell is dropped before any texture read.
uniform float crop_reach_m = 40.0;

varying vec2 atlas_uv;
varying vec3 stem_colour;
varying float height_k;

void vertex() {
	float card_id = UV2.x;
	ivec2 cell;
	// Two instances per cell (CROP_SLOTS): the first and the second segment whose centre lies in it.
	int slot = INSTANCE_ID % CROP_SLOTS;
	bool alive = veg_instance_cell(INSTANCE_ID / CROP_SLOTS, cells, cell);
	vec3 cam = MAIN_CAM_INV_VIEW_MATRIX[3].xyz;
	vec2 centre = (vec2(cell) + 0.5) * crop_cell;
	alive = alive && distance(centre, cam.xz) * metres_per_unit < crop_reach_m;
	CropSegment s;
	if (alive) {
		alive = crop_segment(cell, slot, s);
	}
	float distance_m = 0.0;
	vec2 p = vec2(0.0);
	if (alive) {
		p = s.position / metres_per_unit;
		float ground = shrub_drawn_ground(p, shrub_lattice_height(p));
		distance_m = distance(vec3(p.x, ground, p.y), cam) * metres_per_unit;
		alive = crop_drawn(distance_m, s.fade);
		float mesh = crop_mesh[s.kind];
		// A short strip (stubble) has the vertical card only.
		alive = alive && !(mesh > 1.5 && card_id > 0.5);
		if (alive) {
			float row_m = crop_spacing[s.kind];
			float height = s.height;
			float length_m = crop_segment_m;
			vec3 v = VERTEX;
			float style = crop_style[s.kind];
			float u = s.mirror ? 1.0 - UV.x : UV.x;
			vec2 across_up; // (across the row, up) in metres
			float along = v.x * length_m;
			if (card_id < 0.5) {
				across_up = vec2(0.0, v.y * height);
				atlas_uv = vec2(0.5 * u, (style + UV.y) / 4.0);
				height_k = v.y;
			} else if (card_id < 1.5) {
				across_up = vec2(s.lean * v.y * height * crop_lean, v.y * height);
				atlas_uv = vec2(0.5 * u, (style + UV.y) / 4.0);
				height_k = v.y;
			} else {
				across_up = vec2(v.z * row_m * crop_canopy_width, crop_canopy_height * height);
				atlas_uv = vec2(0.5 + 0.5 * u, (style + UV.y) / 4.0);
				height_k = 1.0;
			}
			vec2 at_m = s.position + s.dir * along + s.normal * across_up.x;
			vec3 world = vec3(at_m.x / metres_per_unit, ground + across_up.y / metres_per_unit, at_m.y / metres_per_unit);
			world += wind_offset(world, height_k, s.phase * 6.2831853) * min(height, 1.0);
			VERTEX = world - NODE_POSITION_WORLD;
			// Head and stem colours of the kind: the harvest tone on the terrain's share of parcels, the
			// per-parcel tone and saturation shift with the crop saturation and the soil patches
			// under the plant (the terrain's ground, TASK-250b), the segment's own tint.
			vec3 head = crop_head[s.kind];
			vec3 stem = crop_stem[s.kind];
			if (fract(s.pid * 13.7 + 0.31) < harvest_share) {
				head = mix(head, crop_harvest[s.kind], 0.85);
				stem = mix(stem, crop_harvest[s.kind] * 0.85, 0.85);
			}
			int parcel_id = int(s.pid * 127.0 + 0.5);
			vec2 shift = pv_parcel_shift(parcel_id);
			float vary = pv_patch_factor(s.position, parcel_id, 0.0) * mix(0.9, 1.1, s.tint);
			head = pv_apply_shift(head, shift, crop_saturation) * vary;
			stem = pv_apply_shift(stem, shift, crop_saturation) * vary;
			COLOR = vec4(head, 1.0);
			stem_colour = stem;
		}
	}
	if (!alive) {
		VERTEX = vec3(0.0);
		atlas_uv = vec2(0.0);
		stem_colour = vec3(0.0);
		height_k = 0.0;
	}
}

void fragment() {
	vec4 texel = texture(card, atlas_uv);
	if (texel.a < 0.5) {
		discard;
	}
	vec3 colour = mix(stem_colour, COLOR.rgb, texel.g) * texel.r;
	ALBEDO = colour * mix(root_darkening, 1.0, height_k) * cloud_shadow_factor((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xz);
	ROUGHNESS = 0.9;
	// Ground-like lighting on both faces: always the up normal (view space), whatever the face.
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
}
