shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;
uniform sampler2D plankton : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D reef : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tissue : filter_linear_mipmap, repeat_enable;
uniform sampler2D currents : filter_linear, repeat_disable;
uniform vec2 center;
uniform vec2 span;
uniform float focus;
uniform vec2 lamp;
uniform vec3 grab;
uniform float power;
uniform vec4 pulse; // position, head glow, whistle radius
uniform vec3 glow_color : source_color;
uniform vec4 world_bounds = vec4(-1050.0, -720.0, 3300.0, 720.0);
uniform float modular_bg = 0.0;
uniform vec4 sun_zones[4];
uniform int sun_count = 0;

float falloff(vec2 p,float width){return exp2(-dot(p,p)/(width*width));}
float hash(vec2 p){
	vec3 q=fract(p.xyx*vec3(.1031,.103,.0973));
	q+=dot(q,q.yzx+33.33);
	return fract((q.x+q.y)*q.z);
}
vec3 floc(vec2 p, float size, float blur,float t){
	vec2 id=floor(p);
	float h=hash(id);
	vec2 center_point=.5+(.41-size*.9)*sin(vec2(35.,69.)*h+t*(vec2(.55,.43)+h));
	vec2 local=fract(p)-center_point;
	float d=length(local)/(size*(h*h+.135));
	float point=exp2(-d*d/(.18+blur));
	float coma=exp2(-6.*d)*.41;
	vec3 dye=mix(vec3(.12,.65,.84),vec3(.94,.91,.62),smoothstep(.63,.98,hash(id+1.11)));
	return dye*(point+coma)*(.7+.3*sin(25.*h+t))*(1.-smoothstep(.36,.5,length(fract(p)-.5)))/(1.+blur);
}
void fragment(){
	vec2 uv=SCREEN_UV-.5;
	vec2 w=uv*span+center;
	float t=TIME*.15;
	vec2 flow=texture(currents,(w+vec2(1280.,960.))/vec2(4800.,1920.)).rg*255.-128.;
	vec2 drift=w-.078*flow;
	vec2 st=(drift+vec2(1060.,630.))/vec2(2048.,1260.);
	vec2 p=(drift-center*.18)/1870.;
	vec3 granule=textureLod(tissue,p*.42+vec2(.025*t,.018*t),2.1).rgb;
	vec3 foam=textureLod(tissue,p*1.27+granule.r*.058+vec2(-.025*t,.013*t),2.2).rgb;
	float cloud=.43*granule.r+.42*foam.r+.15*granule.g;
	// Oblique shafts, broken up by long-wave curtains high above the pond.
	float path=(p.x+.39*p.y)+.018*granule.r;
	float shafts=textureLod(tissue,vec2(path*1.86+t*.021,t*.043),2.8).r;
	shafts+=.52*textureLod(tissue,vec2(path*6.41-t*.074,.18+t*.034),2.3).r;
	float sky=clamp(1.05-1.2*(uv.y+.5),0.,1.);
	float sun_mask = 1.0;
	if (modular_bg > 0.5) {
		sun_mask = 0.0;
		for (int i = 0; i < 4; i++) {
			if (i >= sun_count) break;
			vec4 sz = sun_zones[i];
			float sd = length(w - sz.xy) / max(sz.z, 1.0);
			sun_mask = max(sun_mask, (1.0 - smoothstep(0.35, 1.25, sd)) * sz.w);
		}
	}
	vec3 col=mix(vec3(.001,.018,.039),vec3(.015,.225,.281),cloud*cloud*(modular_bg > 0.5 ? .58 : 1.37));
	col+=vec3(.007,.13,.154)*pow(shafts,2.)*(modular_bg > 0.5 ? (0.45 + 0.85 * sky) : sky)*(.71+.45*focus)*sun_mask;
	col+=vec3(.004,.105,.124)*falloff(uv-vec2(-.18,-.27),.305)*(modular_bg > 0.5 ? (0.18 + 0.82 * sun_mask) : 1.0);
	col+=vec3(.014,.012,.064)*granule.r*(modular_bg > 0.5 ? 0.55 : 1.0);
	col*=.66+.34*focus;
	vec2 caustic=texture(tissue,st*.76+.015*t).rg-.46;
	st+=caustic*.005+vec2(sin(w.y*.009+t*.92),cos(w.x*.01+t*.7))*.0024;
	if (modular_bg < 0.5) {
		vec3 distant=textureLod(reef,st*vec2(-.92,.97)+vec2(.37,-.052)+center*.000115,3.45).rgb;
		col+=distant*vec3(.15,.31,.42);
		float resolve=smoothstep(450.,1040.,span.x);
		vec3 garden=textureLod(reef,st,clamp(.14+focus*.57,0.,3.)*resolve).rgb;
		float visibility=(1.11-.23*focus)*(.51+cloud*.68+.46*shafts);
		col=col*(1.-garden.g*.72)+garden*visibility;
		// A nearer bed of fronds has its own parallax and slower current.
		vec2 sway=vec2(sin(drift.y*.014+t*1.7),cos(drift.x*.008-t*1.43));
		vec2 layer=.019*(drift-center)+sway*4.8+caustic*3.;
		vec2 sheet=(drift+layer+vec2(1060.,630.))/vec2(2048.,1260.);
		col+=textureLod(plankton,sheet,(.14+.41*focus)*resolve).rgb*(.54-.07*focus);
	} else {
		// Deep dark abyssal water column; modular parallax reef & plankton props layer above.
		col *= 0.44 + 0.56 * sun_mask;
	}
	col+=vec3(.21,.29,.32)*foam.b*foam.b*granule.r*.23;
	vec2 b_mid = (world_bounds.xy + world_bounds.zw) * 0.5;
	vec2 b_half = (world_bounds.zw - world_bounds.xy) * 0.5;
	float limit=max(abs(w.y-b_mid.y)-b_half.y,abs(w.x-b_mid.x)-b_half.x);
	col*=1.-.94*smoothstep(-103.,76.,limit+42.*sin(p.x*51.+cloud));
	vec2 eye=drift-pulse.xy;
	vec2 light=drift-lamp;
	col+=vec3(1.,.51,.115)*power*(.141*falloff(light,112.)+.058*falloff(light,43.));
	col+=glow_color*((.037+.177*pulse.z)*falloff(eye,95.)+(.014+.043*pulse.z)*falloff(eye,46.));
	// The pickup field is visible only while carrying a loose segment.
	if(grab.z>.0){
		float near_tip=length(w-grab.xy);
		float boundary=length(w-pulse.xy);
		col*=1.-.53*smoothstep(456.,486.,boundary);
		col+=glow_color*(.26*exp(-abs(near_tip-98.)/8.)+.082*falloff(w-grab.xy,96.));
		col+=glow_color*.12*exp(-abs(boundary-465.)/7.);
	}
	float whistle=abs(length(eye)+4.*foam.r-pulse.w*465.);
	col+=glow_color*float(pulse.w>0.)*(1.-pulse.w)*exp(-whistle/21.)*.44;
	col+=floc((w-center*.21)/56.+vec2(.03*t,.21*t),.068,1.12,t)*.46;
	col+=floc((w-center*.34)/126.+vec2(.07*t,.11*t),.087,1.62,t)*.46;
	col+=floc((drift-center*.07)/69.+vec2(.06*t,.14*t),.033,.14+abs(1.-focus)*.49,t)*.91;
	col+=floc(drift/33.+vec2(.13*t,.11*t),.03,.045,t)*.77;
	col+=floc((w+center*.26)/183.+vec2(0.,.097*t),.17,1.97-.62*focus,t*.71)*.32;
	ALBEDO=col;
}
