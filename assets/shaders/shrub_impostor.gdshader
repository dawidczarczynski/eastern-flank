shader_type spatial;
render_mode world_vertex_coords, cull_disabled, specular_disabled;
// The GPU-placed shrub impostors (TASK-217a, ADR 0033; ShrubField's far layer). A chunk is a
// MultiMesh of the TreeImpostors quad with one instance per shrub grid cell and no per-instance
// data: the cell comes from INSTANCE_ID and the chunk's `cells` (instance uniform), the shrub from
// shrub_rules.gdshaderinc (the twin of ShrubRules) and the map textures bound once per map. The
// picture is the baked atlas of the shrub's source model (tree_impostor_view.gdshaderinc, lit by
// the scene as the forest impostors are), tinted to its kind's colour; each shrub is drawn from
// its own point of the hand-over band around mesh_reach (the mesh layer draws it nearer) to its
// point of the band around impostor_reach. A cell without a shrub collapses to a point.

#include "res://assets/shaders/shrub_impostor_body.gdshaderinc"
