shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
void fragment(){
	vec2 edge = min(UV,1.0-UV);
	float cut = edge.x + edge.y - .07;
	if (cut < 0.) discard;
	float rim = min(min(edge.x,edge.y),cut);
	vec2 grid = abs(fract(UV*vec2(9.,9.)+.5)-.5);
	float lattice = 1.-smoothstep(.008,.026,min(grid.x,grid.y));
	float border = 1.-smoothstep(.003,.009,rim);
	float stripe = step(.90,UV.y)*step(.5,fract(UV.x*16.+UV.y*8.));
	ALBEDO = mix(vec3(.06,.20,.30),vec3(.38,.87,1.),max(border,lattice*.39));
	ALPHA = .22 + border*.47 + stripe*.16 + lattice*.09;
}
