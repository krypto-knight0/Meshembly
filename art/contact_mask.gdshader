shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;
uniform sampler2D diffuse : source_color, hint_default_white, filter_linear_mipmap_anisotropic;
uniform float opacity = 1.;
uniform vec2 category;
uniform bool tailored = false;

#include "res://art/bone_visibility.gdshaderinc"
void vertex() {
	hidden_weight = bone_mask(VERTEX_ID);
}

void fragment() {
	if (hidden_weight > 0.) discard;
	if(tailored){
		// Built-in faces and hair share a single opaque atlas.
		float face=(UV.y<.4375 && UV.x<.44)?1.:0.;
		float hair=(UV.y<.375 && UV.x>.875)?1.:0.;
		ALBEDO=vec3(face,hair,0.);
	}else{
		if (texture(diffuse,UV).a*opacity < min(opacity,.32)) discard;
		ALBEDO = vec3(category,0.);
	}
}
