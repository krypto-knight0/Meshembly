shader_type canvas_item;
render_mode unshaded;

uniform float library = 0.;
uniform vec2 offset;
uniform float focus_x = .5;

// A softly lit cyclorama with a faint grid on the studio floor.
void fragment() {
	vec2 p = (UV - vec2(focus_x,.415) + offset)*vec2(1.77778,1.);
	float r = length(p);
	float halo = exp(-3.9*r*r);
	vec3 col = vec3(.052,.068,.125);
	col += mix(vec3(.11,.39,.42),vec3(.33,.26,.54),smoothstep(-.46,.43,p.x))*halo;
	col += vec3(.18,.2,.24)*exp(-9.*r*r);
	float d = p.y - .25;
	vec2 uv = vec2(p.x, .46) * 1.1/max(.035,d+.12);
	vec2 grid = abs(fract(uv+.5)-.5) / max(fwidth(uv),vec2(.001));
	float rule = 1.-smoothstep(0.,1.,min(grid.x,grid.y));
	col += vec3(.20,.28,.36)*exp(-abs(d)*11.)*halo;
	col += vec3(.08,.12,.16)*rule*smoothstep(.01,.19,d)*halo;
	col *= 1.-.48*smoothstep(.45,1.,r);
	col *= 1.-library*.34*smoothstep(.23,.35,abs(p.x));
	COLOR = vec4(col,1.);
}
