// One byte per vertex, shared by the color and contact passes. Indexed draws
// interpolate across each triangle, so any hidden corner removes the face.
uniform int vertex_base = -1;
uniform sampler2D hidden_vertices : filter_nearest, repeat_disable, hint_default_black;
varying highp float hidden_weight;

float bone_mask(int vertex_id) {
	if (vertex_base < 0) return 0.;
	int id = vertex_id + vertex_base;
	return texelFetch(hidden_vertices, ivec2(id % 1024, id / 1024), 0).r;
}
