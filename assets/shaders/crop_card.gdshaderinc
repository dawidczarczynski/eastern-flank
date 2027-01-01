// The cards of one standing-crop row segment (TASK-217d, TASK-249; CropPlantField), shared by the
// compute-compacted draw (crop_compacted.gdshader: the segments crop_cells.glsl appended) and the
// vertex-derived fallback (crop_plants.gdshader: every cell derives its segment itself).
// CropStripMesh has three quads: a vertical strip card, the same card leaned 70 degrees across the
// row, and a thin canopy card at ear height. The alpha-tested atlas (CropTexture) holds the
// shading (red), the head mask (green) and the cut-out (alpha); heads take the crop colour
// (CropKind colour, harvest tone on the same parcels as the terrain shader's rows), stems its
// furrow colour.
//
// The ring's edge (TASK-249, VegetationRing): over crop_ring's band every plant sinks into the
// ground (its height times veg_ring_height) and its albedo blends into the terrain colour under it
// (crop_ground_colour: the terrain shader's mean crop colour of the parcel, with the satellite
// hue, the parcel's shift and patches and the canopy tone, from TerrainGround's own values), so
// the ring has no visible end. CropPlantRules.ground_colour is the GDScript reference.
// The including shader includes crop_plant_rules.gdshaderinc (and with it the vegetation hash)
// first.

#include "res://assets/shaders/vegetation_ring.gdshaderinc"
#include "res://assets/shaders/wind.gdshaderinc"
#include "res://assets/shaders/cloud_shadow.gdshaderinc"
#ifdef SCENE_LOOK
#include "res://assets/shaders/scene_ground.gdshaderinc"
#endif
#include "res://assets/shaders/parcel_variation.gdshaderinc"
#ifdef SCENE_LOOK
#include "res://assets/shaders/field_structure.gdshaderinc"
#endif
#include "res://assets/shaders/satellite_colour.gdshaderinc"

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
// plant height) and width (over the row spacing).
uniform float crop_lean = 0.364;
uniform float crop_canopy_height = 0.92;
uniform float crop_canopy_width = 1.7;
uniform float root_darkening = 0.55;
// The cards' own albedo factor before the ground blend (1 near; the mid band's crop_far_albedo,
// TASK-251: its coarse cards self-occlude more than the near plants, so its field mean meets the
// toned ground).
uniform float card_albedo = 1.0;
// The terrain's crop colour under a plant (TerrainGround's values, CropPlantField.GROUND_PARAMS):
// plant / furrow / harvest colours (linear), the plant share of a row (crop_row.y), the canopy
// tone (CropKind.canopy_tone), the crop saturation, the satellite hue share and its mip level, and
// on a real parcel the extra hue share of the layer.
uniform vec3 ground_plant[10];
uniform vec3 ground_furrow[10];
uniform vec3 ground_harvest[10];
uniform vec2 ground_row[10];
uniform vec3 ground_canopy[10];
uniform float ground_saturation = 1.2;
uniform float ground_tint = 0.5;
uniform float ground_tint_lod = 4.0;
uniform bool ground_real = false;
uniform float ground_parcel_hue = 0.15;

varying vec2 atlas_uv;
varying vec3 stem_colour;
varying float height_k;
// The terrain colour under the plant (rgb) and how far the plant has blended into it (a).
varying vec4 ground_blend;

// The terrain's patches in the field at `p_m` (metres), with the battle look its structure
// (TASK-350).
vec3 crop_field_factor(int kind, int parcel_id, vec2 p_m, vec2 dir) {
#ifdef SCENE_LOOK
	return fs_factor(p_m, dir, kind, parcel_id, 0.0);
#else
	return vec3(pv_patch_factor(p_m, parcel_id, 0.0));
#endif
}

// CropPlantRules.ground_colour: the terrain's mean colour of a crop parcel of `kind` (parcel id
// `pid`, 0..1) at `p_m` (metres) as the terrain shader reads it far from its rows: the plant and
// furrow colours mixed by the row's plant share, the harvest tone, the parcel's shift with the crop
// saturation, the satellite layer's hue, the soil patches and the canopy tone.
// `patch_k`: the patches or the structure of the field at the plant (crop_field_factor).
vec3 crop_ground_colour(int kind, float pid, vec2 p_m, vec3 patch_k) {
	vec3 plant = ground_plant[kind];
	vec3 furrow = ground_furrow[kind];
	if (fract(pid * 13.7 + 0.31) < harvest_share) {
		plant = mix(plant, ground_harvest[kind], 0.85);
		furrow = mix(furrow, ground_harvest[kind] * 0.85, 0.85);
	}
	vec3 c = mix(furrow, plant, ground_row[kind].y);
	int parcel_id = int(pid * 127.0 + 0.5);
	c = pv_apply_shift(c, pv_parcel_shift(parcel_id), ground_saturation);
	if (satellite_on) {
		vec2 p = p_m / metres_per_unit;
		vec2 uv = (p - satellite_rect.xy) * satellite_rect.zw;
		vec2 inside = min(uv, 1.0 - uv) / satellite_edge;
		float coverage = clamp(min(inside.x, inside.y), 0.0, 1.0);
		vec3 layer = textureLod(satellite_map, clamp(uv, vec2(0.0), vec2(1.0)), ground_tint_lod).rgb;
		c = mix(c, satellite_hue(c, layer), ground_tint * coverage);
		if (ground_real) {
			vec3 own = mix(vec3(dot(layer, SATELLITE_LUMA)), layer, satellite_saturation) * satellite_gain;
			c = mix(c, satellite_hue(c, own), ground_parcel_hue * coverage);
		}
	}
	c *= patch_k;
	return c * ground_canopy[kind];
}

// The card vertex of a segment, computed in crop_card (custom functions may not write varyings or
// built-ins: the caller's vertex() copies these into them).
struct CropCard {
	vec3 world;
	vec2 atlas_uv;
	float height_k;
	vec3 head;
	vec3 stem;
	vec4 ground_blend;
};

// Places vertex `v` (CropStripMesh: x along 0..1 centred, y up 0..1, z across; `uv`, `card_id`) of
// a segment and gives its colours: `kind`, its centre `position` and its row's `dir` / `normal`
// (metres), its `height` (metres, already sunk by the ring), lean (+-1), mirror, tint and wind
// phase rolls, parcel id `pid`, the drawn ground `ground` (world units), the ring's `blend`, the
// card's length along the row `length_m` and its canopy's width `canopy_m` (metres; the near
// segment: crop_segment_m and crop_canopy_width x the row spacing, the mid band its own, TASK-251).
// False for a vertex the kind does not draw.
bool crop_card(
		vec3 v, vec2 uv, float card_id, int kind, vec2 position, vec2 dir, vec2 normal, float height,
		float lean, bool mirror, float tint, float phase, float pid, float ground, float blend,
		float length_m, float canopy_m, out CropCard c) {
	c = CropCard(vec3(0.0), vec2(0.0), 0.0, vec3(0.0), vec3(0.0), vec4(0.0));
	float mesh = crop_mesh[kind];
	// A short strip (stubble) has the vertical card only.
	if ((mesh > 1.5 && card_id > 0.5) || height <= 0.0) {
		return false;
	}
	float style = crop_style[kind];
	float u = mirror ? 1.0 - uv.x : uv.x;
	vec2 across_up; // (across the row, up) in metres
	float along = v.x * length_m;
	if (card_id < 0.5) {
		across_up = vec2(0.0, v.y * height);
		c.atlas_uv = vec2(0.5 * u, (style + uv.y) / 4.0);
		c.height_k = v.y;
	} else if (card_id < 1.5) {
		across_up = vec2(lean * v.y * height * crop_lean, v.y * height);
		c.atlas_uv = vec2(0.5 * u, (style + uv.y) / 4.0);
		c.height_k = v.y;
	} else {
		across_up = vec2(v.z * canopy_m, crop_canopy_height * height);
		c.atlas_uv = vec2(0.5 + 0.5 * u, (style + uv.y) / 4.0);
		c.height_k = 1.0;
	}
	vec2 at_m = position + dir * along + normal * across_up.x;
	vec3 world = vec3(at_m.x / metres_per_unit, ground + across_up.y / metres_per_unit, at_m.y / metres_per_unit);
	c.world = world + wind_offset(world, c.height_k, phase * 6.2831853) * min(height, 1.0);
	// Head and stem colours of the kind: the harvest tone on the terrain's share of parcels, the
	// per-parcel tone and saturation shift with the crop saturation and the soil patches under the
	// plant (the terrain's ground, TASK-250b), the segment's own tint.
	vec3 head = crop_head[kind];
	vec3 stem = crop_stem[kind];
	if (fract(pid * 13.7 + 0.31) < harvest_share) {
		head = mix(head, crop_harvest[kind], 0.85);
		stem = mix(stem, crop_harvest[kind] * 0.85, 0.85);
	}
	int parcel_id = int(pid * 127.0 + 0.5);
	vec2 shift = pv_parcel_shift(parcel_id);
	vec3 patch_k = crop_field_factor(kind, parcel_id, position, dir);
	vec3 vary = patch_k * mix(0.9, 1.1, tint);
	c.head = pv_apply_shift(head, shift, crop_saturation) * vary;
	c.stem = pv_apply_shift(stem, shift, crop_saturation) * vary;
	c.ground_blend = vec4(blend > 0.0 ? crop_ground_colour(kind, pid, position, patch_k) : vec3(0.0), blend);
#ifdef SCENE_LOOK
	// the battle look's ground colours (TASK-317c), compiled in only there (SceneGround.shader_of):
	// behind a uniform branch this code cost 0.3 ms in a crop field.
	float soft = scene_soft(c.world.xz, 1.0);
	c.head = scene_ground_colour(c.head, soft, 1.0);
	c.stem = scene_ground_colour(c.stem, soft, 1.0);
	c.ground_blend.rgb = scene_ground_colour(c.ground_blend.rgb, soft, 1.0);
#endif
	return true;
}

void fragment() {
	vec4 texel = texture(card, atlas_uv);
	if (texel.a < 0.5) {
		discard;
	}
	vec3 colour = mix(stem_colour, COLOR.rgb, texel.g) * texel.r * mix(root_darkening, 1.0, height_k) * card_albedo;
	// The ring's edge: at its end the plant is the terrain's colour (VegetationRing.blend).
	colour = mix(colour, ground_blend.rgb, ground_blend.a);
	ALBEDO = colour * cloud_shadow_factor((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xz);
	ROUGHNESS = 0.9;
	// Ground-like lighting on both faces: always the up normal (view space), whatever the face.
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
}
