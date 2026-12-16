shader_type spatial;
render_mode unshaded, cull_disabled;
uniform sampler2D diffuse : source_color, hint_default_white, filter_linear_mipmap_anisotropic;

uniform vec4 tint : source_color = vec4(1.0);
uniform float exposure = 1.0;
uniform float shade_depth = 1.0;
uniform float rim_power = 1.0;
uniform float blink = 0.0;
uniform vec4 eye_box = vec4(0.0);
uniform vec4 lid_tone : source_color = vec4(1.0);
uniform vec3 eye_fit = vec3(0.0);
uniform bool mmd_face = false;
uniform float head_turn = -0.16;
uniform vec3 face_style = vec3(1.0,0.8,0.16);
#include "res://art/bone_visibility.gdshaderinc"
varying vec3 face;
void vertex() {
	hidden_weight = bone_mask(VERTEX_ID);
	face = CUSTOM0.xyz;
}
// Each point's threshold is the fraction of a half-turn at which it
// enters shadow. Mirror the contour when the key crosses the nose.
float face_light(vec2 p) {
	p.x *= sign(head_turn);
	float jaw = smoothstep(.35,1.05,-p.y);
	float cheek = .5+.36*p.x*(1.+.48*jaw)-.09*jaw;
	cheek += .045*(1.-smoothstep(.0,.26,abs(p.y+.29)));
	float bridge = clamp((p.y+.46)*6.,0.,1.);
	vec2 tip = vec2((p.x+.017+.015*bridge)*(18.+19.*bridge),(p.y+.39)*12.);
	float nose = 1.-smoothstep(.0,1.,length(tip));
	float lip = 1.-smoothstep(.0,1.,length((p-vec2(0.,-.72))*vec2(11.,36.)));
	float threshold = clamp(cheek-.355*nose-.165*lip,.025,.975);
	float feather = .004+.18*face_style.z;
	float angle = abs(head_turn);
	float band = smoothstep(-feather,feather,threshold-angle);
	return mix(1.,band,smoothstep(.0,.12,angle))*(1.-smoothstep(.88,1.,angle));
}
void fragment() {
	if (hidden_weight > 0.) discard;
	vec3 n = normalize(NORMAL);
	vec4 pixel = texture(diffuse, UV)*tint;
	if (pixel.a < min(tint.a,0.32)) discard;
	vec3 base = pixel.rgb;
	if (blink > .001 && eye_box.z>0. && face.z>eye_fit.z) {
		vec2 p = vec2(abs(face.x-eye_fit.x),1.-face.y)*1180.8;
		p = (p-eye_box.xy)/eye_box.zw;
		p.y += p.x*eye_fit.y;
		float edge = 1.-smoothstep(.84,1.06,length(vec2(p.x,p.y*.84)));
		float line = mix(-.96,.43,blink)-.34*p.x*p.x;
		float lid = 1.-smoothstep(line-.09,line+.11,p.y);
		float under = smoothstep(1.08-.75*blink,1.26-.75*blink,p.y);
		float lash = (1.-smoothstep(.09,.23,abs(p.y-line)))*(1.-smoothstep(.72,.97,abs(p.x)));
		vec3 skin = lid_tone.rgb*(.97+.04*p.y);
		base = mix(base,skin,max(lid,under)*edge*smoothstep(.0,.22,blink));
		base = mix(base,vec3(.115,.068,.095),lash*smoothstep(.0,.28,blink));
	}
	// Narrow transitions keep the cel bands readable on textured faces.
	float key = dot(n,normalize(vec3(-.46,.68,.81)));
	float lit = smoothstep(.05,.14,key);
	float highlight = smoothstep(.76,.83,key);
	vec3 shade = mix(vec3(1.)-vec3(.35,.31,.16)*shade_depth,vec3(.99,.98,1.),lit);
	vec3 color = base * (shade + vec3(.085,.062,.035)*highlight);
	if (mmd_face) {
		float light = face_light(UV2);
		vec3 skin = vec3(1.055,1.027,1.015)-vec3(.28,.405,.36)*(1.-light)*face_style.y;
		color = mix(color,base*skin,face_style.x);
	}
	float rim = 1.-smoothstep(.18,.37,abs(dot(n,VIEW)));
	float warm = smoothstep(.28,.63,dot(n,normalize(vec3(.92,.34,-.25))));
	float cool = smoothstep(.26,.68,dot(n,normalize(vec3(-.9,.44,-.35))));
	color += rim_power*(vec3(.96,.52,.20)*warm+vec3(.32,.60,.99)*cool)*(.085+.38*rim);
	ALBEDO = color*exposure;
}

