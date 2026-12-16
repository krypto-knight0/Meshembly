shader_type spatial;
render_mode unshaded,cull_disabled;
uniform sampler2D atlas : source_color,filter_linear_mipmap_anisotropic,repeat_disable;
uniform bool selene = false;
uniform bool delta = false;
uniform bool gale = false;
uniform bool field_suit = false;
uniform bool tailored = false;
uniform float blink = 0.;
uniform float exposure = 1.;
uniform float shade_depth = 1.;
uniform float rim_power = 1.;
uniform vec3 face_style = vec3(1.,.8,.16);
uniform float face_angle = 0.;
#include "res://art/bone_visibility.gdshaderinc"
void vertex(){
	hidden_weight = bone_mask(VERTEX_ID);
}
float bell(float x){return exp(-x*x);}
void fragment(){
	if(hidden_weight>0.) discard;
	vec3 n = normalize(NORMAL);
	vec3 dye = texture(atlas,UV).rgb;
	vec3 base = dye * COLOR.rgb;
	float key = dot(n,normalize(vec3(-.41,.68,.85)));
	float light = smoothstep(.01,.10,key);
	float gloss = smoothstep(.76,.83,key);
	vec3 col = base*(mix(vec3(.63,.67,.79),vec3(.965,.96,1.),light)+.08*gloss);
	if(tailored){
		float tailored_key=dot(n,normalize(vec3(-.54,.65,.78)));
		float diffuse=smoothstep(-.6,.88,tailored_key);
		float band=smoothstep(.005,.21,tailored_key);
		float rim=pow(1.-clamp(n.z,0.,1.),3.);
		float lit=.54*diffuse+.46*band;
		vec3 edge=rim_power*mix(vec3(.38,.57,1.),vec3(1.,.50,.26),smoothstep(-.28,.45,n.x));
		col=base*mix(vec3(.55,.54,.69),vec3(1.04,1.,1.02),lit);
		// Chart bounds lie in the gutters of the tailored atlas.
		bool jacket=UV.y>.50 && UV.y<.825;
		bool cape=!field_suit && !selene && !delta && UV.y>.825 && UV.x>.5;
		bool swatch=UV.x>.875 && UV.y>.375 && UV.y<.5;
		bool webbing=!selene && UV.x>.704 && UV.x<.875 && UV.y>.4375 && UV.y<.50;
		float v=2.*UV.y;
		if(UV.y<.4375 && UV.x<.44){
			vec2 uv=vec2(UV.x/.4375,v/.875);
			// Same millimetre-space arcs as the upper lash roots in vesper_eyes.
			// A moving lid covers the iris without fading or stretching it.
			vec2 p=vec2(abs(uv.x-.5)*151.,(.434-uv.y)*164.);
			if(blink>.001 && p.x<67. && abs(p.y)<20.){
				vec3 shut=texture(atlas,UV+vec2(.4375,0.)).rgb*COLOR.rgb;
				float t=clamp((p.x-14.)/38.,0.,1.);
				float arch=4.*t*(1.-t);
				float top=-5.65+7.35*t+arch*6.18;
				float lower=-5.65+6.15*t-20.*t*(1.-t);
				float lid=mix(top,lower,blink);
				float closed=smoothstep(lid-1.,lid+.1,p.y)*smoothstep(0.,.16,blink);
				base=mix(base,shut,max(closed,smoothstep(.78,1.,blink)));
				float shadow=bell((p.y-lid+1.1)*.55)*arch*sin(3.14159*blink);
				base*=1.-.21*shadow;
			}
			float fringe=smoothstep(.27,.42,uv.y+.028*sin(19.*uv.x));
			// The sculpted face normals already follow the head. Rotate
			// only the face key so the rest of the costume stays lit.
			vec3 key_dir=normalize(vec3(-.54,.65,.78));
			float c=cos(face_angle), s=sin(face_angle);
			key_dir.xz=mat2(vec2(c,-s),vec2(s,c))*key_dir.xz;
			float facing=dot(n,key_dir);
			float feather=.0075+1.125*face_style.z;
			float warm=smoothstep(.1225-feather,.1225+feather,facing);
			float soft=smoothstep(-.6,.88,facing);
			float face_lit=mix(soft,warm,.56*face_style.x);
			vec3 shade=mix(vec3(.85,.78,.83),vec3(.993,1.,.998),face_lit);
			shade*=mix(vec3(.81,.75,.85),vec3(1.),fringe);
			col=base*mix(vec3(1.),shade,1.25*face_style.y*shade_depth);
			float cheek=bell((abs(uv.x-.5)-.255)*11.)*bell((uv.y-.53)*17.);
			col*=mix(vec3(1.),vec3(1.,.993,.996),cheek);
			col+=vec3(.11,.072,.061)*bell((uv.x-.5)*64.)*bell((uv.y-.56)*32.);
			col+=edge*.13*rim;
		}else if(((delta || gale) && swatch && UV.x<.922 && UV.y<.415) || (gale && UV.x<.269 && UV.y>.4375 && UV.y<.5)){
			float warm=smoothstep(-.065,.31,tailored_key);
			col=base*mix(vec3(.85,.78,.83),vec3(.993,1.,.998),.44*diffuse+.56*warm);
			if(gale){
				col=base*mix(vec3(.68,.60,.67),vec3(1.06,1.02,1.),.67*diffuse+.33*warm);
				col+=vec3(.041,.026,.018)*pow(max(0.,dot(n,normalize(vec3(-.36,.56,1.)))),14.);
			}
			col+=edge*.13*rim;
		}else if(UV.y<.375 && UV.x>.875){
			float u=(UV.x*2048.-1800.)/240.;
			v=(UV.y*2048.-8.)/744.;
			float grain=.5+.5*sin(113.09734*u+sin(v*26.)*1.5);
			float strand=.5+.5*sin(25.13274*u+v*6.);
			float offset=(COLOR.a-.5)+.012*grain+.021*(strand-.5)+.027*n.x;
			float sheen=bell(offset*14.)+1.01*bell((offset-.015)*49.);
			// The second band spans adjacent locks. Fine breaks in the
			// reflection follow the fibres as the lower hair swings.
			float wave=COLOR.a-.172+.008*(grain-.5)+.012*(strand-.5)+.026*n.x;
			float luster=bell(wave*14.)+.48*bell((wave+.018)*39.);
			float shine=pow(max(0.,dot(n,normalize(vec3(-.18,.13,1.)))),5.);
			// Keep the navy silhouette distinct beneath the broad highlight.
			col=base*mix(vec3(.44,.45,.58),vec3(.87,.86,.95),.78*diffuse+.22*band);
			if(delta) col=base*mix(vec3(.43,.52,.61),vec3(.98,1.04,1.04),.8*diffuse+.2*band);
			if(field_suit) col=base*mix(vec3(.57,.5,.65),vec3(1.05,1.01,1.04),.78*diffuse+.22*band+.32*smoothstep(.51,.82,base.g));
			// White hair transmits light through the tied lengths. Keep the
			// same ivory midtone on the crown and on back-facing curls.
			if(gale) col=base*mix(vec3(.83,.81,.89),vec3(1.04,1.015,1.04),.8*diffuse+.2*band);
			if(selene) col=base*mix(vec3(.57,.49,.67),vec3(1.08,1.02,1.06),.8*diffuse+.2*band);
			float reflection=(.46+.54*shine)*(.34+.43*strand+.23*grain)*(.30+.87*dye.g)*max(0.,n.z);
			col+=vec3(.144,.174,.254)*(sheen+.72*luster)*reflection;
			col+=vec3(.039,.043,.064)*bell((n.x+.43)*5.)*max(0.,n.z)*(.52+.48*strand);
			col+=vec3(.019,.026,.054)*shine*(.61+.39*grain);
			col+=edge*(.012+.092*rim)*smoothstep(.15,.82,length(n.xy));
		}else{
			if(cape && !FRONT_FACING) col*=vec3(.59,.178,.223)*(1.-.22*smoothstep(.505,.994,UV.x));
			float strap=(webbing || (swatch && UV.x<.935))?1.:0.;
			bool sleeve=UV.x<.269 && UV.y>.4375 && UV.y<.5;
			if(!field_suit && !delta && ((jacket && !selene) || sleeve)){
				// Painted straps share the belt finish. Exclude red piping.
				strap=(1.-smoothstep(.24,.50,dye.g))*(1.-smoothstep(.04,.16,dye.r-dye.g));
				col*=1.-.36*strap;
			}
			float polish=swatch?smoothstep(.82,.86,v):strap;
			float shine=pow(max(0.,dot(n,normalize(vec3(-.37,.48,1.)))),29.);
			float satin=pow(max(0.,dot(n,normalize(vec3(.56,.19,1.)))),11.);
			col+=vec3(.057,.06,.088)*(shine+.38*satin)*(1.+polish*1.9);
			vec3 refl=reflect(-VIEW,n);
			float stripe=dot(refl,normalize(vec3(.3,.9,.26)));
			vec3 metal=base*mix(vec3(.35,.29,.47),vec3(1.,1.03,1.13),smoothstep(-.1,.18,stripe));
			metal+=vec3(.58,.55,.66)*bell((stripe-.33)*7.)+.26*shine;
			// A softer second reflection catches the flatter sections of the belt.
			float strip=bell((stripe-.35)*10.)+.68*bell((refl.x+.42+.34*refl.y)*5.);
			col+=strap*vec3(.115,.124,.16)*strip*max(0.,n.z);
			col=mix(col,metal,swatch?smoothstep(.91,.95,v):0.);
			col+=edge*(.008+.119*rim)*smoothstep(.25,.8,length(n.xy));
		}
		if(UV.y>=.4375 || UV.x>=.44){
			col*=max(.0,1.+(1.-shade_depth)*(1.-lit)*.58);
		}
	}else{
		if(UV.x<.49){
			// Closed-eye painting shares the same bind-space facial coordinates.
			if(blink>.001){
				vec3 shut=texture(atlas,UV+vec2(.46875,0.)).rgb*COLOR.rgb;
				base=mix(base,shut,smoothstep(.05,.93,blink));
			}
			col=base*mix(vec3(.82,.72,.76),vec3(1.03,1.,1.),smoothstep(-.18,.03,key));
		}
		float rim=1.-smoothstep(.17,.45,abs(dot(n,VIEW)));
		vec3 edge=mix(vec3(.27,.57,1.),vec3(1.,.59,.28),smoothstep(-.4,.45,n.x));
		col+=edge*(.04+.31*rim)*smoothstep(.25,.8,length(n.xy))*rim_power;
	}
	ALBEDO=col*exposure;
}
