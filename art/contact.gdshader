shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, fog_disabled;

// A short screen-space ray toward the key light. Only the opaque operator
// writes depth. Run before the glass cover and other translucent effects.
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform int taps : hint_range(3,12) = 8;
uniform float reach = 0.051;
uniform float strength = 0.29;
uniform bool filter_hair = false;
uniform sampler2D contact_mask : repeat_disable, filter_linear;

void vertex() {
	POSITION = vec4(VERTEX.xy,1.0,1.0);
}

float view_z(vec2 uv, mat4 inv) {
	float z = textureLod(scene_depth,uv,0.0).r;
	float d = mix(CLIP_SPACE_FAR,1.0,z);
	return (inv[2].z*d+inv[3].z)/(inv[2].w*d+inv[3].w);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	float z = view_z(uv,INV_PROJECTION_MATRIX);
	if (z < -10.0) discard;
	vec3 light_dir = normalize(vec3(-.46,.68,.81));
	vec4 delta = PROJECTION_MATRIX*vec4(light_dir*reach,0.);
	float w = PROJECTION_MATRIX[2].w*z+PROJECTION_MATRIX[3].w;
	vec2 end = (uv*w+.5*(delta.xy+delta.ww))/(w+delta.w);
	float shadow = 0.;
	bool on_face = filter_hair && textureLod(contact_mask,uv,0.).r > .5;
	for (int i=1; i<=taps; ++i) {
		float t = float(i)/float(taps);
		vec2 probe = mix(uv,end,t);
		if (on_face && textureLod(contact_mask,probe,0.).g > .055) continue;
		float gap = view_z(probe,INV_PROJECTION_MATRIX)-z-light_dir.z*t*reach;
		float hit = smoothstep(.003,.008,gap)*(1.-smoothstep(.075,.14,gap));
		shadow = max(shadow,hit*(1.-.55*t*t));
	}
	ALBEDO = vec3(.065,.063,.16);
	ALPHA = shadow*strength;
}
