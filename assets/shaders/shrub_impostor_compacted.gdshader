shader_type spatial;
render_mode world_vertex_coords, cull_disabled, specular_disabled;
// The GPU-placed shrub impostors, compacted (TASK-236; ShrubField with a RenderingDevice): the
// shrubs shrub_cells.glsl's impostor pass appended (in their hand-over band and in view), one quad
// each, with the picture, tint and light of shrub_impostor.gdshader.

#define COMPACTED_IMPOSTORS
#include "res://assets/shaders/shrub_impostor_body.gdshaderinc"
