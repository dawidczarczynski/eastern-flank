shader_type spatial;
render_mode cull_disabled, specular_disabled;
// The GPU-placed shrubs up close, compacted (TASK-236; ShrubField with a RenderingDevice): the
// real LOD0 model (bark + alpha-scissor leaf cards, foliage_body.gdshaderinc) of one source
// species and variant, drawn from the list shrub_cells.glsl appended the shrubs of that model to
// (CompactedScatterLayer): every instance is a shrub with its transform and variation
// (INSTANCE_CUSTOM: r hue shift, g value factor, b the kind (its colour), a phase), or an unused
// slot whose zero basis collapses it before any work. The compute pass decides the hand-over to
// the impostors (shrub by shrub, the band of shrub_mesh.gdshader), so no LOD band is judged here.

// The linear leaf colour per kind (ShrubRules.bind).
uniform vec3 kind_colors[6];

#define COMPACTED_TREES
#define COMPACTED_KIND_COLOR
#define SHADOW_CASTER_LAYER shadow_caster_shrubs
#include "res://assets/shaders/foliage_body.gdshaderinc"
