shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;
stencil_mode write, compare_always, 1; // overlay_depth.gdshaderinc
// The merged silhouettes of the buildings (TASK-195a, BuildingField; building_body.gdshaderinc):
// no shadow casting, flat normals from the derivatives.
#define BUILDING_LOD 2
#include "res://assets/shaders/building_body.gdshaderinc"
