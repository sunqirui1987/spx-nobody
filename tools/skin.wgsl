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
struct Vary {
 @builtin(position) pos:vec4f, @location(0) p:vec4f, @location(1) n:vec3f,
 @location(2) color:vec4f,@location(3) mask:vec3f,@location(4) uv:vec2f,@location(5) restP:vec3f
}
@vertex fn skinVertex(@builtin(vertex_index) i:u32)->Vary{
 let v=points[i];
 return Vary(project(v.p.xyz),v.p,v.n.xyz,v.base,v.mask.xyz,vec2f(v.n.w,v.mask.w),rest[i].p[2].xyz);
}
fn bead(uv:vec2f)->vec3f{
 let grid=floor(uv);
 let r=random(grid);
 let local=fract(uv)-vec2f(.28+.44*r,.25+.5*random(grid+17.));
 let d=local*vec2f(1.3,1.)/(.07+.19*r*r);
 let z=1.-smoothstep(.68,1.,dot(d,d));
 return vec3f(d*z,z*step(.4,r));
}
@fragment fn skinPixel(a:Vary)->@location(0) vec4f{
 let p=a.p.xyz;let px=screen(a.pos);let n0=normalize(a.n);
 let X=dpdx(p)*1000.;let Y=dpdy(p)*1000.;
 let geom=normalize(cross(Y,X));let facing=geom*sign(dot(geom,n0));
 let surface=normalize(mix(n0,facing,.42));
 let data=sampleSkin(a.uv);
 let pitch=max(length(X),length(Y));
 var micro=0.;
 if(pitch<.72){micro=epidermis(a.restP*1000.)*(1.-smoothstep(.22,.72,pitch));}
 let height=data.x+micro;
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
 let film=clamp(mix(mix(pool.x,pool.y,r.x),mix(pool.z,pool.w,r.x),r.y)/246.,0.,1.)*f.other.w;
 let runoffN=vec3f(dpdx(film),dpdy(film),0.);
 if(a.color.w<0.){
   let light=.39+.78*key+.38*rim+beam+.095*pores;
   let weave=sin(tex.x*6.)*sin(tex.y*8.)*.04;
   return vec4f(a.color.rgb*(light+weave)*(1.-.36*film),1.);
 }
 let mask=a.mask;
 let shadow=1.-min(.92,(.33-.2*f.ages.x)*mask.x+(.75-.57*f.ages.w)*mask.y+.11*mask.z*(1.-f.ages.x));
 let q=abs(p.x);
 let lid=length((p-eye(p)).xy*vec2f(54,85));
 let socket=exp(-lid*lid)*smoothstep(.04,.07,p.z);
 let neck=smoothstep(.075,.148,-p.y);
 let form=(1.-.61*neck)*(1.-.29*socket)*ambient(a.pos)*visibility(p,surface);
 let fill=max(.0,.27+.73*dot(n,f.fill.xyz));
 let irradiance=lightBox(n,sun,vec2f(.481,.808));
 let transmitted=lightBox(surface,sun,vec2f(.481,.808));
 let diffuse=.061+.143*fill+.30*rim+mix(vec3f(irradiance),vec3f(transmitted),vec3f(.54,.29,.15))*1.06;
 let halfV=normalize(sun+back);
 let damp=clamp(f.skin.w*.6+film+.16*f.air.z,0.,1.);
 let drop=bead(tex*.14+vec2f(0,f.key.w*(.066+film*.21)));
 let wetN=normalize(n+vec3f(drop.xy,0)*damp*.9-runoffN*.94);
 let oil=.87+.24*variation-.43*neck;
 let gleam=oil*(pow(max(0.,dot(wetN,halfV)),31.)*(.065+.27*damp)+.46*rim*pow(max(0.,dot(n,normalize(back+f.rim.xyz))),38.));
 let mouth=1.-smoothstep(.05,.6,abs(a.color.w-12.));
 let dye=exp(-1.*mat2x3f(vec3f(.17,.255,.322),vec3f(.042,.19,.14))*data.yz);
 let grain=clamp(1.+pores*(.072+.105*age)+variation*.165+height*.24,.46,1.25);
 let blush=exp(-sq(vec2f(q*68.,p.y*65.)))*f.skin.z;
 let blood=vec3f(1.+.1*f.skin.x+.14*blush-.06*f.skin.y,1.-.05*blush,1.+.09*f.skin.y);
 let albedo=a.color.rgb*dye*blood*mix(vec3f(1),vec3f(.93,.75,.84),mouth);
 var rgb=sqrt(max(vec3f(0),albedo*(diffuse+vec3f(1.7,1.4,1.15)*beam)*form*shadow*grain+gleam*shadow))*vec3f(1.34,1.314,1.38);
 rgb+=vec3f(.085,.048,.02)*beam+min(.12,a.p.w*3.)*vec3f(.32,.64,.56);
 rgb+=damp*drop.z*(.52*exp(-sq((drop.xy-vec2f(-.34,.4))*4.))-.1*drop.y-.035);
 let sheen=dot(normalize(sun+back),wetN);
 rgb+=film*vec3f(.84,.88,.92)*pow(max(0.,sheen),110.)*.62;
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
