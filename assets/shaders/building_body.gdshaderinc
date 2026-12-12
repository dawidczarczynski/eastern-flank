// The buildings of the chunked world (TASK-195a, BuildingField): flat colour masses until the
// facades of TASK-196. A tile of one LOD is one mesh whose vertices carry their building's data:
// COLOR.rgb the wall / roof colour, CUSTOM0.xyz the building's anchor (its centroid at its base,
// tile-local, kept inside its LOD0 tile) and CUSTOM0.w its hand-over phase, UV2.x 1 for a small
// footprint (BuildingLod.SMALL_AREA_M2), UV2.y the height of its top (world units, for the far
// shadow). The including shader defines BUILDING_LOD (0, 1, 2) and, for LOD0 / LOD1,
// BUILDING_CASTS; a building another LOD draws collapses to a point here.
#include "res://assets/shaders/cloud_shadow.gdshaderinc"
#include "res://assets/shaders/far_shadow.gdshaderinc"
#include "res://assets/shaders/building_lod.gdshaderinc"
#ifdef BUILDING_CASTS
#define SHADOW_CASTER_LAYER shadow_caster_buildings
#include "res://assets/shaders/shadow_caster.gdshaderinc"
#endif

// The tile mask (BuildingField): one R8 texel per LOD0 tile, BuildingLod.MASK_* bits.
uniform sampler2D building_mask : filter_nearest, repeat_disable;
// x, z of the mask's first tile corner, tiles per world unit.
uniform vec3 building_mask_rect = vec3(0.0, 0.0, 1.0);
uniform float building_roughness = 0.9;

varying vec3 v_world;
varying flat float v_top;

int building_mask_at(vec2 p) {
	ivec2 size = textureSize(building_mask, 0);
	ivec2 t = ivec2(floor((p - building_mask_rect.xy) * building_mask_rect.z));
	if (t.x < 0 || t.y < 0 || t.x >= size.x || t.y >= size.y) {
		return 0;
	}
	return int(texelFetch(building_mask, t, 0).r * 255.0 + 0.5);
}

void vertex() {
	vec3 anchor = (MODEL_MATRIX * vec4(CUSTOM0.xyz, 1.0)).xyz;
	// The viewport's camera also in the shadow passes (CAMERA_POSITION_WORLD is the light there).
	float d = distance(anchor, MAIN_CAM_INV_VIEW_MATRIX[3].xyz);
	int mask = building_mask_at(anchor.xz);
	bool skip = building_lod_drawn(d, CUSTOM0.w, mask, UV2.x > 0.5) != BUILDING_LOD;
#ifdef BUILDING_CASTS
	if (!skip) {
		skip = shadow_caster_skipped(
				anchor, CUSTOM0.w, MAIN_CAM_INV_VIEW_MATRIX, INV_VIEW_MATRIX, PROJECTION_MATRIX);
	}
#endif
	if (skip) {
		VERTEX = vec3(0.0);
	}
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_top = UV2.y;
}

void fragment() {
	vec3 albedo = COLOR.rgb * cloud_shadow_factor(v_world.xz);
#if BUILDING_LOD == 2
	// The silhouette shares its corners between faces: flat normals from the derivatives.
	vec3 flat_normal = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	NORMAL = dot(flat_normal, VIEW) < 0.0 ? -flat_normal : flat_normal;
#endif
	ALBEDO = albedo;
	ROUGHNESS = building_roughness;
	// Baked far sun shadow beyond the real cascades (TASK-234): a building is in it when its top is.
	vec3 receiver = vec3(v_world.x, max(v_world.y, v_top), v_world.z);
	float far_amount = far_shadow_amount(receiver, -VERTEX.z);
	EMISSION = far_shadow_emission(
			far_amount, albedo, NORMAL, VIEW, VIEW_MATRIX, building_roughness, vec3(0.0));
}
