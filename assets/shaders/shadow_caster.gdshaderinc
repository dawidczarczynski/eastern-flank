// Shadow caster rules (TASK-241, ADR 0036 decision 4): which shadow cascades a vegetation caster is
// drawn into. With the baked far shadow the sun has two cascades to 1.5 km (GraphicsQuality
// apply_sun), and Godot draws a caster into every cascade whose light box it touches – a compacted
// or chunked layer's big AABB touches both, so every near shrub, tree and impostor was drawn twice.
// A pixel reads the first cascade when its view depth is below the split (Godot's cascade choice,
// no split blending), so a caster whose whole shadow lies on one side of the split is useless in
// the other cascade: it collapses to a point there before any further vertex work. On top of that
// each layer has its own reach per cascade (main-camera distance of the caster; GraphicsQuality
// `shadow_casters`, data), e.g. a layer that casts only into the first cascade.
//
// The including shader names its layer's global first, e.g.
//   #define SHADOW_CASTER_LAYER shadow_caster_shrubs
// GDScript reference and the globals: ShadowCasterRules (src/presentation/shadow_caster_rules.gd),
// registered off by MapView.build (shadow_caster_cascade.y = 0: every caster as before) and turned
// on with the far bake by BattleController.

// x: view depth (world units) where the first cascade ends; y: orthographic width (world units)
// above which a shadow pass is a later cascade (between the first and second cascade's widths;
// 0 = rules off); z / w: how far a caster and its shadow can reach in view depth per unit of its
// height, nearer to the camera than its base / farther (the camera's and the sun's directions).
global uniform vec4 shadow_caster_cascade;
// The layer's rule: x / y the main-camera distance (world units) up to which a caster is drawn
// into the first / the later cascades; z the height bound of the layer's casters (world units).
global uniform vec4 SHADOW_CASTER_LAYER;

// A layer's reach hands over item by item: each at its own point (`phase`, 0..1) of a band of
// SHADOW_CASTER_BAND x the reach around it (ShadowCasterRules.BAND).
const float SHADOW_CASTER_BAND = 0.1;

float shadow_caster_reach(float reach, float phase) {
	return reach * (1.0 + SHADOW_CASTER_BAND * (2.0 * phase - 1.0));
}

// Whether the caster standing at `origin` (its hand-over `phase`) is left out of this pass: only in
// an orthographic shadow pass (the sun's), never in the main camera's passes.
bool shadow_caster_skipped(vec3 origin, float phase, mat4 main_inv_view, mat4 inv_view, mat4 projection) {
	if (shadow_caster_cascade.y <= 0.0 || projection[3][3] < 0.5) {
		return false;
	}
	vec3 cam = main_inv_view[3].xyz;
	if (distance(inv_view[3].xyz, cam) < 1.0e-3 && dot(inv_view[2].xyz, main_inv_view[2].xyz) > 0.99999) {
		return false;
	}
	vec4 rule = SHADOW_CASTER_LAYER;
	float depth = dot(cam - origin, main_inv_view[2].xyz);
	float camera_distance = distance(origin, cam);
	if (2.0 / projection[0][0] < shadow_caster_cascade.y) {
		return depth - rule.z * shadow_caster_cascade.z > shadow_caster_cascade.x || camera_distance >= shadow_caster_reach(rule.x, phase);
	}
	return depth + rule.z * shadow_caster_cascade.w < shadow_caster_cascade.x || camera_distance >= shadow_caster_reach(rule.y, phase);
}

