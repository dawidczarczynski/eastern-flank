shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;
// LOD0 of the buildings (TASK-195a, BuildingField; building_body.gdshaderinc).
#define BUILDING_LOD 0
#define BUILDING_CASTS
#include "res://assets/shaders/building_body.gdshaderinc"
