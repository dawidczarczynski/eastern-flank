shader_type spatial;
stencil_mode write, compare_always, 1; // overlay_depth.gdshaderinc
// The merged parts of a unit model (TASK-232, ADR 0037): ModelMerge folds every rigid part of a
// pivot's subtree into one mesh, so a whole model is one draw (plus its shadow) instead of one per
// part and material. What the parts' own materials did now comes from the vertices:
// - CUSTOM0.xyz: the point camo.gdshader painted (the part's vertex + its `part_origin`), so the
//   pattern, wear and mud stay exactly where they were.
// - CUSTOM1.xyz: the part's local up axis in this mesh (camo's object-space normal.y is the normal
//   along it); CUSTOM1.w: paint slot + 16 * spin slot.
// - CUSTOM2.xyz: the pivot a spinning part turns about (wheels about their axle, legs about the
//   hip, both about Z); CUSTOM2.w: the bits of the pivots between this mesh's owner and the part.
// - CUSTOM3.xyz: the skin's `part_origin` (each soldier's skin tone).
// The paints are `paint` rows of PAINT_TEXELS vec4 per slot (ModelMerge._paint_rows): kind 0 = camo
// (camo_paint.gdshaderinc), 1 = plain PBR (a StandardMaterial3D), 2 = skin (skin.gdshader).

#include "res://assets/shaders/camo_paint.gdshaderinc"

const int PAINT_TEXELS = 11;
const int MAX_SLOTS = 16;

uniform vec4 paint[176];
#ifdef SCENE_LOOK
// SceneGround.unit_values: light, edge, colourless edge, tone; from, full (world units), colour;
// knee, middle and hue of the paint.
global uniform vec4 scene_unit_light;
global uniform vec4 scene_unit_reach;
global uniform vec4 scene_unit_paint;
#endif
// The unit's weathering seed and wreck burn (as camo.gdshader), shared by every part.
instance uniform float wear_seed = 0.0;
instance uniform float burnt = 0.0;
// Angles (rad, about Z) of the spinning parts: x wheels, y left leg, z right leg (ModelMerge.sync).
instance uniform vec3 spin = vec3(0.0);
// Bits of the pivots that are posed away from their built pose or hidden: their parts are drawn by
// their own mesh, so here they collapse to a point (no triangles).
instance uniform float detached = 0.0;
// The hit flash / death fade (UnitView): rgb linear colour, a its share, blended over the lit
// paint as the unshaded alpha overlay of a separate part would be (no overlay pass: it would not
// collapse the detached parts).
instance uniform vec4 overlay = vec4(0.0);

varying vec3 obj_pos;
varying float obj_nrm_y;
varying flat int slot;
varying flat vec3 skin_origin;

void vertex() {
	obj_pos = CUSTOM0.xyz;
	obj_nrm_y = dot(NORMAL, normalize(CUSTOM1.xyz));
	skin_origin = CUSTOM3.xyz;
	int code = int(CUSTOM1.w + 0.5);
	slot = code % MAX_SLOTS;
	int spin_slot = code / MAX_SLOTS;
	if (spin_slot > 0) {
		float a = spin_slot == 1 ? spin.x : (spin_slot == 2 ? spin.y : spin.z);
		float c = cos(a);
		float s = sin(a);
		vec3 d = VERTEX - CUSTOM2.xyz;
		VERTEX = CUSTOM2.xyz + vec3(c * d.x - s * d.y, s * d.x + c * d.y, d.z);
		NORMAL = vec3(c * NORMAL.x - s * NORMAL.y, s * NORMAL.x + c * NORMAL.y, NORMAL.z);
	}
	int bits = int(CUSTOM2.w + 0.5);
	if ((bits & int(detached + 0.5)) != 0) {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	int base = slot * PAINT_TEXELS;
	vec4 t6 = paint[base + 6];
	vec4 t10 = paint[base + 10];
	float kind = t10.y;
	float specular = 0.5;
	if (kind < 0.5) {
		vec4 t7 = paint[base + 7];
		vec4 t8 = paint[base + 8];
		vec4 t9 = paint[base + 9];
		CamoPaint c;
		c.color_a = paint[base].rgb;
		c.color_b = paint[base + 1].rgb;
		c.color_c = paint[base + 2].rgb;
		c.wear_color = paint[base + 3].rgb;
		c.dust_color = paint[base + 4].rgb;
		c.mud_color = paint[base + 5].rgb;
		c.pattern_scale = t6.x;
		c.base_roughness = t6.y;
		c.metallic = t6.z;
		c.pattern_mode = int(t6.w + 0.5);
		c.pattern_contrast = t7.x;
		c.digital_cells = t7.y;
		c.wear_amount = t7.z;
		c.tint_amount = t7.w;
		c.dust_amount = t8.x;
		c.mud_height = t8.y;
		c.mud_amount = t8.z;
		c.ground_ao_height = t8.w;
		c.streak_amount = t9.x;
		c.fade = t9.y;
		c.fabric = t9.z;
		c.fabric_relief = t9.w;
		c.mask_ao = t10.x;
		vec3 normal = NORMAL;
		vec3 albedo;
		float rough;
		float metal;
		float rim;
		float ao;
		float ao_light;
		camo_shade(c, obj_pos, obj_nrm_y, COLOR, wear_seed, burnt, VERTEX, normal, albedo, rough, metal, rim, ao, ao_light);
		NORMAL = normal;
		RIM = rim * (1.0 - overlay.a);
		RIM_TINT = 0.6;
		AO = ao;
		AO_LIGHT_AFFECT = ao_light;
		ALBEDO = albedo;
		ROUGHNESS = rough;
		METALLIC = metal;
	} else if (kind < 1.5) {
		ALBEDO = paint[base].rgb;
		ROUGHNESS = t6.y;
		METALLIC = t6.z;
	} else {
		// skin.gdshader: each soldier's (part's) tone differs a little, darker and redder where
		// occluded; the occlusion also dims the direct light.
		float person = fract(sin(dot(skin_origin, vec3(12.9898, 78.233, 37.719)) + wear_seed * 7.13) * 43758.5453);
		vec3 col = paint[base].rgb * (0.9 + 0.2 * person) * (1.0 + (COLOR.b - 0.5) * 0.08);
		col *= mix(vec3(0.45, 0.37, 0.35), vec3(1.0), COLOR.g * COLOR.g);
		ALBEDO = col;
		AO = COLOR.g;
		AO_LIGHT_AFFECT = 0.75;
		ROUGHNESS = t6.y;
		specular = 0.35;
	}
	float keep = 1.0 - overlay.a;
	ALBEDO *= keep;
	SPECULAR = specular * keep;
	EMISSION = overlay.rgb * overlay.a;
#ifdef SCENE_LOOK
	// the battle look (TASK-317f): in the dark storm light a camouflaged hull and the ground are
	// one grey. The edges catch the sky and the paint keeps a little light, so that a unit reads
	// against its surroundings about as well as without it (BattleMood "Units"; burnt hulks stay
	// black). Stronger in colour than the paint, and pale paint gets no more light than a mid
	// green, or a sunlit hull would turn white. Pale paint itself is pulled down as the ground is,
	// about a dark green that stays as it was.
	float pale = dot(ALBEDO, vec3(0.2126, 0.7152, 0.0722));
	float pull = (scene_unit_paint.x + scene_unit_paint.y) / (scene_unit_paint.x + pale);
	ALBEDO = mix(vec3(pale), ALBEDO, mix(scene_unit_paint.z, 1.0, clamp(pull, 0.0, 1.0))) * pull;
	float tone = dot(ALBEDO, vec3(0.2126, 0.7152, 0.0722));
	float away = smoothstep(scene_unit_reach.x, scene_unit_reach.y, length(VERTEX)) * (1.0 - burnt) * keep;
	float edge = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	vec3 glow = max(mix(vec3(tone), ALBEDO, scene_unit_reach.z), 0.0) * min(1.0, scene_unit_light.w / max(tone, 0.001));
	EMISSION += (glow * (scene_unit_light.x + scene_unit_light.y * edge * edge * edge) + scene_unit_light.z * edge * edge) * away;
#endif
}
