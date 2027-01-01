shader_type spatial;
stencil_mode write, compare_always, 1; // overlay_depth.gdshaderinc
// Procedural camouflage with used-steel weathering (TASK-029, TASK-062): one material per part.
// The paint itself is camo_paint.gdshaderinc (shared with unit_paint.gdshader, which draws the
// merged parts of a unit model, TASK-232).
// Every mesh using this shader must carry colours (ModelParts helpers always write them; Godot
// would give a mesh without ARRAY_COLOR white = fully worn). Without masks a part would be
// r = 0, g = 1, b = 0.5 (ModelParts.PLAIN_MASK).

#include "res://assets/shaders/camo_paint.gdshaderinc"

uniform vec4 color_a : source_color = vec4(0.30, 0.34, 0.20, 1.0);
uniform vec4 color_b : source_color = vec4(0.23, 0.20, 0.15, 1.0);
uniform vec4 color_c : source_color = vec4(0.13, 0.15, 0.11, 1.0);
uniform float pattern_scale = 9.0;
uniform float base_roughness = 0.8;
uniform float metallic = 0.12;
uniform int pattern_mode = 0;
// Blotch contrast: 1 = the faction colours as they are, lower pulls them towards their mean
// (printed uniform fabric, TASK-085).
uniform float pattern_contrast = 1.0;
uniform float digital_cells = 6.0;
// Paint wear on edges (COLOR.r): chipped to the bare, slightly metallic steel colour.
uniform vec4 wear_color : source_color = vec4(0.38, 0.36, 0.32, 1.0);
uniform float wear_amount = 0.7;
// Per-part brightness variation (COLOR.b).
uniform float tint_amount = 0.1;
// Dust on up-facing surfaces (object-space normal.y).
uniform vec4 dust_color : source_color = vec4(0.56, 0.51, 0.42, 1.0);
uniform float dust_amount = 0.5;
// Mud on the lower part of the model (object-space height; replaces the old dirt_*).
uniform vec4 mud_color : source_color = vec4(0.357, 0.290, 0.208, 1.0);
uniform float mud_height = 0.12;
uniform float mud_amount = 0.8;
// Darkening of the paint just above the ground.
uniform float ground_ao_height = 0.03;
// Rain streaks on vertical faces, sun-faded (desaturated) paint.
uniform float streak_amount = 0.12;
uniform float fade = 0.15;
// Fabric (soldiers' uniforms, TASK-085): 0 = paint; 1 = cloth – creases across the limbs and a
// fine rip-stop weave bumped into the normal (both fade out below ~1 px like the other noises)
// and a soft sheen at grazing angles. `fabric_relief` = crease depth in model units.
uniform float fabric = 0.0;
uniform float fabric_relief = 0.00025;
// Baked occlusion (COLOR.g) as the AO output too (soldiers, TASK-085): 0 = albedo darkening only
// (vehicles), 1 = the ambient light and part of the direct light follow it as well. The two stack
// on purpose: the albedo term keeps creases dark in full sun, the AO term shades the ambient light
// the sky would not reach (armpits, under a brim); the soldier renders were tuned with both.
uniform float mask_ao = 0.0;
// Offset of this part inside the model (set per MeshInstance3D by ModelParts) so the pattern
// and the mud line are continuous across the separate primitives of one model.
instance uniform vec3 part_origin = vec3(0.0);
// Offsets the weathering noises so every unit looks different (set by UnitModels from the unit
// id; the camo pattern itself is the same for all units of a faction).
instance uniform float wear_seed = 0.0;
// Burnt-out wreck (TASK-065): 0 = intact paint, 1 = charred black hull with rusty patches. Set per
// MeshInstance3D while a destroyed vehicle plays its death (the material itself is shared).
instance uniform float burnt = 0.0;

varying vec3 obj_pos;
varying vec3 obj_nrm;

void vertex() {
	obj_pos = VERTEX + part_origin;
	obj_nrm = NORMAL;
}

void fragment() {
	CamoPaint c;
	c.color_a = color_a.rgb;
	c.color_b = color_b.rgb;
	c.color_c = color_c.rgb;
	c.pattern_scale = pattern_scale;
	c.base_roughness = base_roughness;
	c.metallic = metallic;
	c.pattern_mode = pattern_mode;
	c.pattern_contrast = pattern_contrast;
	c.digital_cells = digital_cells;
	c.wear_color = wear_color.rgb;
	c.wear_amount = wear_amount;
	c.tint_amount = tint_amount;
	c.dust_color = dust_color.rgb;
	c.dust_amount = dust_amount;
	c.mud_color = mud_color.rgb;
	c.mud_height = mud_height;
	c.mud_amount = mud_amount;
	c.ground_ao_height = ground_ao_height;
	c.streak_amount = streak_amount;
	c.fade = fade;
	c.fabric = fabric;
	c.fabric_relief = fabric_relief;
	c.mask_ao = mask_ao;
	vec3 normal = NORMAL;
	vec3 albedo;
	float rough;
	float metal;
	float rim;
	float ao;
	float ao_light;
	camo_shade(c, obj_pos, obj_nrm.y, COLOR, wear_seed, burnt, VERTEX, normal, albedo, rough, metal, rim, ao, ao_light);
	if (fabric > 0.0) {
		NORMAL = normal;
		RIM = rim;
		RIM_TINT = 0.6;
	}
	if (mask_ao > 0.0) {
		AO = ao;
		AO_LIGHT_AFFECT = ao_light;
	}
	ALBEDO = albedo;
	ROUGHNESS = rough;
	METALLIC = metal;
}
