// One additive splat per measured line or pigment spot. The two resident
// slices alternate by age parity: adjacent keyframes never evict each other.
struct Feature { frame:vec4f, profile:vec4f }
struct Splat { @builtin(position) pos:vec4f,@location(0) local:vec2f,@location(1) gain:vec2f }
@group(0) @binding(18) var<storage,read> features:array<Feature>;
@group(0) @binding(19) var atlas:texture_2d_array<f32>;
@group(0) @binding(20) var filterAtlas:sampler;
@group(0) @binding(21) var<storage,read> field:array<f32>;
@vertex fn splat(@builtin(vertex_index) k:u32,@builtin(instance_index) id:u32)->Splat{
 let r=features[id];let q=corner(k)*vec2f(1.,6.);
 let axis=r.frame.zw;let sigma=sqrt(r.profile.x*r.profile.x+.00079473);
 let p=r.frame.xy+q.x*r.profile.y*axis+q.y*sigma*vec2f(-axis.y,axis.x);
 return Splat(vec4f((p/200.-1.)*vec2f(1,-1),0,1),q,r.profile.zw*r.profile.x/sigma);
}
@fragment fn relief(a:Splat)->@location(0) vec4f{
 let x=1.-a.local.x*a.local.x;let y=a.local.y;
 let bell=exp(-.5*y*y);
 let h=x*x*dot(a.gain,vec2f(bell-.5*exp(-.125*y*y),y*bell));
 return vec4f(h,0,0,0);
}
@fragment fn pigment(a:Splat)->@location(0) vec4f{
 let x=1.-a.local.x*a.local.x;
 return vec4f(0,a.gain*(x*x*exp(-.5*a.local.y*a.local.y)),0);
}
fn spline(t:f32)->vec4f{
 let a=1.-t;
 return vec4f(a*a*a,4.-6.*t*t+3.*t*t*t,4.-6.*a*a+3.*a*a*a,t*t*t)/6.;
}
fn skinField(uv:vec2f,age:u32)->vec4f{
 let q=uv*96.-.5;let b=vec2i(floor(q))-1;
 let wx=spline(fract(q.x));let wy=spline(fract(q.y));
 var result=vec4f(0);
 for(var y=0;y<4;y++){for(var x=0;x<4;x++){
   let j=vec2u(clamp(b+vec2i(x,y),vec2i(0),vec2i(95)));
   let k=age*36864u+j.x+96u*j.y;
   result+=wx[x]*wy[y]*vec4f(field[k],field[k+9216u],field[k+18432u],field[k+27648u]);
 }}
 return result;
}
fn sampleSkin(uv:vec2f)->vec3f{
 
 let right=select(1u,3u,f.ages.w>0.);
 let even=select(0u,2u,f.ages.z>0.);
 var hue=vec4f(0);var fine=vec3f(0);
 if(f.ages[even]>0.){
  hue+=skinField(uv,even)*f.ages[even];fine+=textureSampleLevel(atlas,filterAtlas,uv,0,0.).xyz*f.ages[even];
 }
 if(f.ages[right]>0.){
  hue+=skinField(uv,right)*f.ages[right];fine+=textureSampleLevel(atlas,filterAtlas,uv,1,0.).xyz*f.ages[right];
 }
 return vec3f(hue.z*.001+fine.x,clamp(hue.xy+vec2f(3.91,3.77),vec2f(-1.2),vec2f(1.2))*hue.w+fine.yz);
}
// Intersect a jittered three-dimensional cell field in rest space. Distances
// are in millimetres, so chart boundaries do not interrupt the pores.
fn epidermis(p:vec3f)->f32{
 let g=p*1.72;let cell=floor(g);
 var d=vec2f(4.);
 for(var z=-1;z<=1;z++){for(var y=-1;y<=1;y++){for(var x=-1;x<=1;x++){
  let k=cell+vec3f(f32(x),f32(y),f32(z));let r=k.xy+k.z*vec2f(41,73);
  let offset=k+.15+.7*vec3f(random(r),random(r+19.),random(r+43.))-g;
  let a=dot(offset,offset);
  d=vec2f(min(d.x,a),min(d.y,max(d.x,a)));
 }}}
 let dist=sqrt(d);
 return .013*smoothstep(.0,.21,dist.y-dist.x)-.048*exp(-47.*d.x);
}
// All fitted subjects share an immutable atlas. A chart coordinate belongs
// to the rest vertex, so head rotation, aging and skin grabs cannot slide it.
@group(0) @binding(52) var portraits:texture_2d_array<f32>;
fn chartSample(uv:vec2f)->vec4f{
 let pt=uv*f.chart.w;
 if(any(pt<vec2f(0.))||any(pt>=f.chart.yz-1.)){return vec4f(0.);}
 let st=(pt+.5)/vec2f(textureDimensions(portraits));
 let rgba=textureSampleLevel(portraits,filterAtlas,st,i32(f.chart.x),0.);
 return vec4f(rgba.rgb/max(.00392,rgba.a),rgba.a);
}
struct Vary {
 @builtin(position) pos:vec4f, @location(0) p:vec4f, @location(1) n:vec3f,
 @location(2) color:vec4f,@location(3) mask:vec3f,@location(4) uv:vec2f,@location(5) restP:vec3f,@location(6) chartUV:vec2f,@location(7) regions:vec4f,@location(8) detail:vec2f
}
@vertex fn skinVertex(@builtin(vertex_index) i:u32)->Vary{
 let v=points[i];
 // Interpolate coverage, never categorical IDs across a region seam.
 let region=u32(max(0.,v.base.w));
 var coverage=vec4f(vec4u(vec4u(region)==vec4u(12,19,20,21)));
 let lower=step(256.,rest[i].p[3].w);
 let profileValue=rest[i].n[1].w;
 if(rest[i].n[2].w>0. && region!=20u){
   coverage.x=1.-smoothstep(3.6,8.8,profileValue+lower*.9);
 }
 let lash=select(0.,profileValue,region==18u || region==19u);
 return Vary(project(v.p.xyz),v.p,v.n.xyz,v.base,v.mask.xyz,vec2f(v.n.w,v.mask.w),rest[i].p[2].xyz,vec2f(rest[i].n[3].w,rest[i].mask.w),coverage,vec2f(lash,lower));
}
fn bead(uv:vec2f)->vec3f{
 let grid=floor(uv);
 let r=random(grid);
 let local=fract(uv)-vec2f(.28+.44*r,.25+.5*random(grid+17.));
 let d=local*vec2f(1.3,1.)/(.07+.19*r*r);
 let z=1.-smoothstep(.68,1.,dot(d,d));
 return vec3f(d*z,z*step(.4,r));
}

// Small moving water threads visually connect nearby beads on the face.
fn rainThreads(p:vec3f, wet:f32)->vec2f{
 let front=smoothstep(.050,.092,p.z);
 let exposed=front*smoothstep(.22,.69,wet);
 if(exposed<=0.){return vec2f(0);}
 let lateral=118.*p.x+2.8*(p.z-.075)*sign(p.x);
 let lane=floor(lateral);
 let seed=random(vec2f(lane,23.));
 let offset=random(vec2f(lane,47.));
 let age=fract(f.key.w*mix(.23,.47,seed)+offset);
 let head=mix(.106,.064,offset)-mix(.109,.161,seed)*pow(age,1.46);
 let y=p.y-head;
 let x=fract(lateral)-mix(.26,.74,seed)+.11*sin(p.y*57.+offset*6.28);
 let halfWidth=mix(.065,.125,offset);
 let trail=(1.-smoothstep(.022,halfWidth,abs(x)))
           *smoothstep(-.001,.003,y)*(1.-smoothstep(.009,.026+.036*seed,y));
 let tip=exp(-sq(vec2f(x/halfWidth,y/.0026)));
 let visible=exposed*smoothstep(.57,.85,seed)*(1.-smoothstep(.88,1.,age));
 return vec2f(trail,tip)*visible;
}

fn waterSoftbox(reflection:vec3f, direction:vec3f, extent:vec2f)->f32{
 let lateral=normalize(cross(vec3f(0,1,0),direction));
 let vertical=cross(direction,lateral);
 let facing=dot(reflection,direction);
 let box=abs(vec2f(dot(reflection,lateral),dot(reflection,vertical))) / (max(.025,facing)*extent);
 return smoothstep(.08,.36,facing)*(1.-smoothstep(.52,1.39,max(box.x,box.y)));
}

@fragment fn skinPixel(a:Vary)->@location(0) vec4f{
 let p=a.p.xyz;let px=screen(a.pos);let n0=normalize(a.n);
 let X=dpdx(p)*1000.;let Y=dpdy(p)*1000.;
 let geom=normalize(cross(Y,X));let facing=geom*sign(dot(geom,n0));
 let cheekLight=vec3f(p.x*8.,p.y*5.,(p.z-.005)*9.);
 let soft=smoothstep(.05,.092,p.z)*(1.-smoothstep(.064,.09,abs(p.y)))*f.finish.x;
 let fitted=select(0.,1.,f.chart.y>0.);
 let surface=normalize(mix(mix(n0,facing,mix(.42,.16,fitted)),cheekLight,soft*.53));
 let data=sampleSkin(a.uv);
 let pitch=max(length(X),length(Y));
 var micro=0.;
 if(pitch<.72){micro=epidermis(a.restP*1000.)*(1.-smoothstep(.22,.72,pitch));}
 let faceUV=a.restP.xy*1000.;
 let oilZone=exp(-sq(faceUV*vec2f(.052,.030)))+.66*exp(-sq((faceUV-vec2f(0,57))*vec2f(.022,.044)));
 // Keep local pores even in broad soft light. Coarser relief belongs to
 // the shared age rig, not to the individual captured in the chart.
 let height=mix((data.x+micro)*(1.-.73*f.finish.x),
                data.x*(.10+.13*f.ages.z+.48*f.ages.w)+micro*(.71+.23*oilZone),fitted);
 let tx=cross(Y,surface);let ty=cross(surface,X);let det=dot(tx,X);
 let slope=(tx*dpdx(height)+ty*dpdy(height))*sign(det)/max(.00001,abs(det));
 let n=normalize(surface-clamp(slope,vec3f(-.52),vec3f(.52))*(1.-.44*f.ages.w));

 let tex=(p.xy+vec2f(.37,.14)*p.z)*1000.;
 let pores=random(floor(a.uv*4096.))-.5;
 let variation=noise(tex*.26)-.5;
 let age=f.ages.z+1.52*f.ages.w+.14*f.ages.y;
 let sun=f.key.xyz;let back=f.back.xyz;
 let key=max(0.,dot(n,sun));
 let rim=max(0.,dot(n,f.rim.xyz));
 let beam=lamp(px);
 let m=vec2f(512.)*a.uv-.5;let low=floor(m)/512.;let r=fract(m);
 let delta=vec2f(1./512.,0.);
 let pool=vec4f(f32(filmMass[wetCell(low)]),f32(filmMass[wetCell(low+delta)]),f32(filmMass[wetCell(low+delta.yx)]),f32(filmMass[wetCell(low+delta.xx)]));
 let rain=rainWetness();
 let filmGain=max(f.other.w,select(sqrt(rain),1.,f.eyeL.w>=1.));
 let film=clamp(mix(mix(pool.x,pool.y,r.x),mix(pool.z,pool.w,r.x),r.y)/246.,0.,1.)*filmGain;
 let runoffN=vec3f(dpdx(film),dpdy(film),0.);
 let thread=rainThreads(p,rain);
 let threadHeight=dot(thread,vec2f(.25,.66));
 let threadSlope=vec3f(dpdx(threadHeight),dpdy(threadHeight),0.);
 if(a.color.w<0.){
   let light=.39+.78*key+.38*rim+beam+.095*pores;
   let weave=sin(tex.x*6.)*sin(tex.y*8.)*.04;
   let absorption=rain*(.35+.65*smoothstep(-.06,.88,surface.y))
                  *(.62+.38*noise(tex*vec2f(.032,.013)));
   let fabricWet=clamp(.68*absorption+.65*film,0.,1.);
   let sheen=pow(max(0.,dot(n,normalize(sun+back))),24.);
   return vec4f(a.color.rgb*(light+weave*(1.-.6*fabricWet))*(1.-.54*fabricWet)
                +vec3f(.068,.074,.079)*fabricWet*sheen,1.);
 }
 let mask=a.mask;
 let shadow=1.-min(.92,(.33-.2*f.ages.x)*mask.x*f.groom.w+(.75-.57*f.ages.w)*mask.y+.11*mask.z*f.groom.y*(1.-f.ages.x));
 let q=abs(p.x);
 let lid=length((p-eye(p)).xy*vec2f(54,85));
 let socket=exp(-lid*lid)*smoothstep(.04,.07,p.z);
 let neck=smoothstep(.075,.148,-p.y);
 let form=(1.-(.61-.38*f.finish.x)*neck)*(1.-(.29-.29*f.finish.x)*socket)*mix(ambient(a.pos)*visibility(p,surface),.94,.74*f.finish.x);
 let fill=max(.0,.27+.73*dot(n,f.fill.xyz));
 let irradiance=lightBox(n,sun,vec2f(.481,.808));
 let transmitted=lightBox(surface,sun,vec2f(.481,.808));
 let diffuse=mix(.061+.143*fill+.30*rim+mix(vec3f(irradiance),vec3f(transmitted),vec3f(.54,.29,.15))*1.06,vec3f(.83+.145*fill+.16*key),.87*f.finish.x);
 let halfV=normalize(sun+back);
 let rainFilm=rain*(.075+.21*smoothstep(-.2,.85,surface.y))
              *mix(.46,1.,noise(tex*vec2f(.25,.055)));
 let damp=clamp(f.skin.w*.6+film+rainFilm+.16*f.air.z,0.,1.);
 let drop=bead(tex*.14+vec2f(0,f.key.w*(.066+film*.21)));
 let threadN=threadSlope.x*f.right.xyz-threadSlope.y*f.up.xyz;
 let wetN=normalize(n+vec3f(drop.xy,0)*damp*.9-runoffN*.94-threadN*.70);
 let mouth=mix(1.-smoothstep(.05,.6,abs(a.color.w-12.)),a.regions.x,fitted);
 let oil=(.87+.24*variation-.43*neck)*(1.-.55*f.finish.x+.5*f.finish.w)
   *mix(1.,.55+.52*oilZone+.70*mouth,fitted);
 let gleam=oil*(pow(max(0.,dot(wetN,halfV)),31.)*(.065+.27*damp)+.46*rim*pow(max(0.,dot(n,normalize(back+f.rim.xyz))),38.));
 let dye=exp(-1.*mat2x3f(vec3f(.17,.255,.322),vec3f(.042,.19,.14))*data.yz);
 let grain=clamp(1.+(pores*(.072+.105*age)+variation*.165+height*.24)*(1.-.92*f.finish.x),.46,1.25);
 let blush=exp(-sq(vec2f(q*68.,p.y*65.)))*f.skin.z;
 let blood=vec3f(1.+.1*f.skin.x+.14*blush-.06*f.skin.y,1.-.05*blush,1.+.09*f.skin.y);
 var pigmentBase=a.color.rgb;
 if(fitted>0. && a.restP.z>.046){
   let inner=dot(a.regions.yzw,vec3f(1));
   let skin=smoothstep(.046,.071,a.restP.z)*(1.-inner);
   // Fade to the local dermal tone before the chart reaches the jaw or
   // hairline. Do not carry source lighting across an uncovered area.
   let mm=(a.chartUV-vec2f(160.,200.))*vec2f(.5,-.5);
   let contour=1.-smoothstep(.78,.996,length(mm/vec2f(73.,99.)));
   let texel=chartSample(a.chartUV);
   let w=smoothstep(.01,.83,texel.a)*skin*contour*(1.-mouth);
   let reflectance=texel.rgb*texel.rgb*exp(vec3f(.52,.72,.82)*f.design.w)*.59;
   let perioral=exp(-sq((mm-vec2f(0,-55))*vec2f(.028,.064)));
   let baseTone=mix(vec3f(.314,.190,.138),vec3f(.184,.090,.073),perioral)*exp(vec3f(.52,.72,.82)*f.design.w);
   pigmentBase=mix(pigmentBase,baseTone,skin*(.63+.33*perioral)*(1.-.65*mouth));
   pigmentBase=mix(pigmentBase,reflectance,.90*w);
 }
 let lipColor=mix(vec3f(.93,.75,.84),vec3f(.79,.68,.69),fitted);
 let albedo=pigmentBase*mix(dye,vec3f(1),f.finish.x*.72)*blood*mix(vec3f(1),mix(lipColor,vec3f(1.12,.31,.49),f.groom.z),mouth);
 var rgb=sqrt(max(vec3f(0),albedo*(diffuse+vec3f(1.7,1.4,1.15)*beam)*form*shadow*grain+gleam*shadow))*vec3f(1.34,1.314,1.38);
 // Wet inner eyelids are translucent, unlike the interior of the mouth.
 if(fitted==0. && a.color.w>18.5 && a.color.w<21.5 && p.y>.002){
   let tear=vec3f(.71,.446,.39)*(.85+.15*key);
   rgb=mix(rgb,tear,f.finish.x*.78);
 }
 if(fitted>0.){
   // A thin shadow under the lashes and a soft, moist lower lid.
   let across=(p.x-eye(p).x)*1000.;
   let aperture=1.-smoothstep(10.,17.,abs(across));
   rgb=mix(rgb,vec3f(.76,.578,.495)*(.65+.26*key+.23*aperture),a.regions.y*.70);
   rgb*=1.-.88*a.detail.x;
   // The upper lip receives less sky light. Break up the lower lip sheen
   // with grooves fixed in the surface chart, even while the jaw moves.
   let lowerLip=a.detail.y;
   let crease=noise(a.chartUV*vec2f(1.41,.19));
   let lipGlint=.48*exp(-sq((a.chartUV-vec2f(157.,324.))*vec2f(.037,.23)))+pow(max(0.,dot(wetN,halfV)),12.)
        +.48*pow(max(0.,dot(wetN,normalize(f.fill.xyz+back))),18.);
   rgb+=mouth*(vec3f(.185,.171,.154)*lipGlint*lowerLip*(.24+crease)
            +vec3f(.115,.086,.076)*(lowerLip-.85)-lowerLip*vec3f(.056,.061,.035)+vec3f((crease-.5)*.022));
   rgb*=1.-.55*a.regions.z-.59*a.regions.w;
   // Subtle capillary colour and cooler beard areas. Rest-space noise is
   // constant across different viewpoints and follows the moving surface.
   let capillaries=noise(faceUV*.23)+.48*noise(faceUV*.59)-.74;
   let beardZone=smoothstep(.036,.077,-p.y)*smoothstep(.055,.091,p.z)*(1.-mouth);
   let pigmentVariation=vec3f(.024,-.006,-.012)*capillaries-vec3f(.031,.014,.004)*beardZone;
   rgb*=vec3f(.988,.997,.966)+pigmentVariation;
 }
 let arch=abs(p.y-(.034+.002*exp(-sq(vec2f((q-.041)*70.,0.)))));
 let brow=(1.-smoothstep(.001,.004,arch))*smoothstep(.01,.024,q)*(1.-smoothstep(.04,.056,q))*smoothstep(.052,.084,p.z);
 rgb*=1.-brow*f.finish.x*.09;
 // Prevent re-lighting the deep shadows already present in the fitted chart.
 let bounce=soft*exp(-sq(vec2f((q-.049)*46.,(p.y+.021)*27.)));
 rgb+=bounce*(1.-smoothstep(.28,.68,rgb.r))*vec3f(.133,.084,.055);
 rgb*=mix(vec3f(1.),vec3f(1.026,1.,.969),soft);
 rgb+=vec3f(.085,.048,.02)*beam+min(.12,a.p.w*3.)*vec3f(.32,.64,.56);
 rgb+=damp*drop.z*(.52*exp(-sq((drop.xy-vec2f(-.34,.4))*4.))-.1*drop.y-.035);
 let sheen=dot(normalize(sun+back),wetN);
 let coat=clamp(film+rainFilm*.54+threadHeight*1.22,0.,1.);
 if(coat>0.){
   let reflection=reflect(-back,wetN);
   let keyReflection=waterSoftbox(reflection,sun,vec2f(.24,.38));
   let rimReflection=waterSoftbox(reflection,f.rim.xyz,vec2f(.15,.37));
   let fresnel=.0204+.9796*pow(1.-max(0.,dot(back,wetN)),5.);
   let reflected=vec3f(1.,.965,.92)*keyReflection
                +vec3f(.61,.72,.85)*rimReflection*.85;
   let shine=reflected*min(.55,3.1*fresnel)
            +vec3f(.88,.92,.96)*pow(max(0.,sheen),86.)*.25;
   let transmission=rgb*rgb*(1.-coat*(.062+.23*fresnel));
   rgb=sqrt(max(vec3f(0),transmission+coat*shine));
 }
 if(f.finish.y>.002 && f.groom.x<=.01 && p.y>.06){
   let hair=(1.-f.ages.x)*smoothstep(-.002,.013,p.y-frontHairline(p)+.005*pores)*smoothstep(.013,.051,p.z)
     *smoothstep(.002,.01,f.finish.y)*(1.-f.ages.w);
   rgb=mix(rgb,vec3f(.074,.076,.084)+.15*(1.-f.air.w)+.058*variation,hair*.98);
 }
 return vec4f(rgb*(1.-.16*neck),1.);
}


// Cosine-weighted irradiance from a rectangular source, integrated across
// the visible solid angle. extents are half dimensions divided by distance.
fn lightBox(n:vec3f,axis:vec3f,extent:vec2f)->f32{
 let u=normalize(cross(vec3f(0,1,0),axis));let v=cross(axis,u);
 var sum=0.;var total=0.;
 for(var j=0;j<8;j++){for(var i=0;i<4;i++){
  let q=(vec2f(f32(i),f32(j))+.5)*vec2f(.5,.25)-1.;
  let d=axis+u*q.x*extent.x+v*q.y*extent.y;
  let dist2=dot(d,d);
  let w=select(.65,1.8,max(abs(q.x),abs(q.y))<.55)/(dist2*dist2);
  sum+=max(0.,dot(n,d))*w;total+=w;
 }}
 return sum/total;
}
