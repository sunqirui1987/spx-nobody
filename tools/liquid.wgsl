// Position-based incompressible fluid. Particle mass is 200 g / 34800.
// Gradients and multipliers use kernel-radius units to avoid cancellation.
const countWater=34800u;
const spacing=.0017912;
const support=.0037615;
const dtWater=1./360.;
const volumeRatio=.1079797;
struct Liquid { p:vec4f, velocity:vec4f, predicted:vec4f, correction:vec4f }
struct Neighborhood { n:u32, link:u32, lambda:f32, density:f32, ids:array<u32,64> }
@group(0) @binding(7) var<storage,read_write> water:array<Liquid>;
@group(0) @binding(8) var<storage,read> drops:array<Liquid>;
@group(0) @binding(26) var<storage,read_write> buckets:array<atomic<u32>>;
@group(0) @binding(27) var<storage,read_write> neighbors:array<Neighborhood>;
@group(0) @binding(28) var<storage,read> glassShape:array<vec4f>;
@group(0) @binding(29) var faceUV:texture_2d<f32>;
@group(0) @binding(30) var<storage,read_write> deposits:array<atomic<u32>>;
@group(0) @binding(31) var<storage,read> filmMass:array<u32>;
@group(0) @binding(32) var<storage,read_write> filmNext:array<atomic<u32>>;
@group(0) @binding(33) var liquidZ:texture_depth_2d;
@group(0) @binding(34) var behind:texture_2d<f32>;
@group(0) @binding(35) var thickness:texture_2d<f32>;
fn bucket(c:vec3i)->u32{
 let q=vec3u(c)&vec3u(63u);return q.x|(q.y<<6u)|(q.z<<12u);
}
fn wetCell(uv:vec2f)->u32{
 let q=vec2u(clamp(uv*512.,vec2f(0),vec2f(511)));return q.x+q.y*512u;
}
struct MapUV { @builtin(position) pos:vec4f,@location(0) uv:vec2f }
@vertex fn contactVertex(@builtin(vertex_index) i:u32)->MapUV{
 let v=points[i];return MapUV(project(v.p.xyz),vec2f(v.n.w,v.mask.w));
}
@fragment fn contactPixel(a:MapUV)->@location(0) vec2f{return a.uv;}
@compute @workgroup_size(64) fn pour(@builtin(global_invocation_id) id:vec3u){
 let i=id.x;if(i>=countWater){return;}
 let q=glassShape[i];let centerP=vec3f(-.004,-.018,.03);
 let aim=(f.aim.xy-center-vec2f(f.right.w,f.up.w))/(1870.13*f.back.w);
 let hit=centerP+f.right.xyz*aim.x-f.up.xyz*aim.y+f.back.xyz*.063;
 let source=centerP+f.back.xyz*.36+f.right.xyz*.119-f.up.xyz*.10;
 let p=source+q.x*f.right.xyz+q.y*f.up.xyz+q.z*f.back.xyz;
 let t=.134+.3*q.z;
 let v=(hit-source)/t+vec3f(0,4.905*t,0)+1.05*(p-source)+.015*(q.w-.5)*f.up.xyz;
 water[i]=Liquid(vec4f(p,1.),vec4f(v,0),vec4f(p,0),vec4f(0));
}
@compute @workgroup_size(64) fn hashWater(@builtin(global_invocation_id) id:vec3u){
 let i=id.x;if(i>=countWater||water[i].p.w<=0.){return;}
 let d=water[i];
 let q=(pixel(d.p.xyz).xy*f.size.xy-f.size.zw+center-f.aim.xy)/130.;
 let wind=exp(-sq(q))*f.pull.w*(q.x*f.right.xyz-q.y*f.up.xyz);
 let v=d.velocity.xyz+dtWater*(12.*wind-vec3f(0,9.81,0));
 let p=d.p.xyz+dtWater*v;
 water[i].predicted=vec4f(p,0);
 let cell=bucket(vec3i(floor(p/support)));
 neighbors[i].link=atomicExchange(&buckets[cell],i+1u);
}
@compute @workgroup_size(64) fn gatherWater(@builtin(global_invocation_id) id:vec3u){
 let i=id.x;if(i>=countWater||water[i].p.w<=0.){return;}
 let p=water[i].predicted.xyz;let origin=vec3i(floor(p/support));var n=0u;
 for(var z=-1;z<=1;z++){for(var y=-1;y<=1;y++){for(var x=-1;x<=1;x++){
   var h=atomicLoad(&buckets[bucket(origin+vec3i(x,y,z))]);
   while(h>0u && n<64u){
     let j=h-1u;h=neighbors[j].link;
     let d=p-water[j].predicted.xyz;
     if(j!=i && dot(d,d)<support*support){neighbors[i].ids[n]=j;n++;}
   }
 }}}
 neighbors[i].n=n;
}
@compute @workgroup_size(64) fn pressure(@builtin(global_invocation_id) id:vec3u){
 let i=id.x;if(i>=countWater||water[i].p.w<=0.){return;}
 let p=water[i].predicted.xyz;var sum=vec3f(0);var norm=0.;var density=1.;
 for(var k=0u;k<neighbors[i].n;k++){
  let j=neighbors[i].ids[k];let r=(p-water[j].predicted.xyz)/support;
  let q=max(.0,1.-dot(r,r));density+=q*q*q;
  let grad=(-6.*1.5666815*volumeRatio)*q*q*r;
  sum+=grad;norm+=dot(grad,grad);
 }
 density*=1.5666815*volumeRatio;
 neighbors[i].density=density;
 neighbors[i].lambda=-max(0.,density-1.)/(dot(sum,sum)+norm+.035);
}
@compute @workgroup_size(64) fn correctWater(@builtin(global_invocation_id) id:vec3u){
 let i=id.x;if(i>=countWater||water[i].p.w<=0.){return;}
 let p=water[i].predicted.xyz;
 var delta=vec3f(0);var viscosity=vec3f(0);
 for(var k=0u;k<neighbors[i].n;k++){
  let j=neighbors[i].ids[k];let r=(p-water[j].predicted.xyz)/support;
  let q=max(0.,1.-dot(r,r));let w=q*q*q;
  let tension=.0048*(length(r)-.48)*q;
  let lambda=neighbors[i].lambda+neighbors[j].lambda-.00065*w*w*w*w;
  delta-=r*((6.*1.5666815*volumeRatio)*lambda*q*q+tension);
  viscosity+=(water[j].velocity.xyz-water[i].velocity.xyz)*w;
 }
 water[i].correction=vec4f(delta*support+.016*dtWater*viscosity,0);
}
@compute @workgroup_size(64) fn updateWater(@builtin(global_invocation_id) id:vec3u){
 let i=id.x;if(i>=countWater||water[i].p.w<=0.){return;}
 let d=water[i].correction.xyz;
 water[i].predicted+=vec4f(d*min(1.,spacing*.32/max(.000001,length(d))),0);
}
@compute @workgroup_size(64) fn contactWater(@builtin(global_invocation_id) id:vec3u){
 let i=id.x;if(i>=countWater||water[i].p.w<=0.){return;}
 let old=water[i].p;var p=water[i].predicted.xyz;var v=(p-old.xyz)/dtWater;
 let coord=vec2i(pixel(p).xy);let dim=vec2i(textureDimensions(occlusion));
 var alive=old.w;var skin=0.;
 if(all(coord>vec2i(1))&&all(coord<dim-2)){
   let z=surfaceDepth(coord);let h=z-dot(p-vec3f(-.004,-.018,.03),f.back.xyz)+spacing*.5;
   if(h>0.&&h<.018&&z>-.24){
    let dx=surfaceDepth(coord+vec2i(1,0))-surfaceDepth(coord-vec2i(1,0));
    let dy=surfaceDepth(coord+vec2i(0,1))-surfaceDepth(coord-vec2i(0,1));
    let n=normalize(f.back.xyz+(-f.right.xyz*dx+f.up.xyz*dy)*(935.*f.back.w/f.size.y));
    let incoming=max(0.,-dot(n,v));let uv=textureLoad(faceUV,coord,0).xy;
    let seed=random(vec2f(f32(i),f.extra.y));
    p+=f.back.xyz*h;
    v=(v+n*incoming*1.065)*.56;
    if(uv.x>0. && (seed<.29||length(v)<.35)){
      atomicAdd(&deposits[wetCell(uv)],1024u);alive=0.;
    }
    skin=1.;
   }
 }
 if(p.y< -.29||distance(p,vec3f(0))>.61){alive=0.;}
 water[i].p=vec4f(p,alive);
 water[i].velocity=vec4f(v*min(1.,5./max(.00001,length(v))),skin);
}
// Each UV texel stores units of 1/1024 particle. Below the pinning threshold
// a bead remains stationary. Larger drops split their outgoing mass.
@compute @workgroup_size(64) fn runoff(@builtin(global_invocation_id) id:vec3u){
 let i=id.x;let amount=filmMass[i];if(amount==0u){return;}
 let uv=vec2f(f32(i%512u),f32(i/512u));let r=random(uv);
 let dt=min(f.extra.x,.05);
 let mass=u32(max(0.,f32(amount)-(52.+480.*f.pull.w)*dt));
 let free=max(0.,f32(mass)-180.-460.*r);
 let outgoing=u32(free*min(.91,dt*(25.+sqrt(free)*.91)));
 atomicAdd(&filmNext[i],mass-outgoing);
 if(i>=513u&&outgoing>0u){
  let dest=i-512u;
  let side=select(dest-1u,dest+1u,r>.5);
  let branch=u32(f32(outgoing)*.36*r);
  atomicAdd(&filmNext[dest],outgoing-branch);atomicAdd(&filmNext[side],branch);
 }
}
@vertex fn waterVertex(@builtin(vertex_index) k:u32,@builtin(instance_index) i:u32)->Quad{
 let q=corner(k);let p=drops[i].p;
 if(p.w<=0.){return Quad(vec4f(2,2,2,1),q,i);}
 let c=project(p.xyz);
 return Quad(vec4f(c.xy+q*spacing*.88*1870.13*f.back.w/f.size.zw,c.zw),q,i);
}
@fragment fn waterDepth(a:Quad)->@builtin(frag_depth) f32{
 let rr=dot(a.uv,a.uv);
 if(rr>1.||a.pos.z>textureLoad(occlusion,vec2i(a.pos.xy),0)+.001){discard;}
 return a.pos.z-.0011*sqrt(1.-rr);
}
@fragment fn waterColumn(a:Quad)->@location(0) f32{
 let rr=dot(a.uv,a.uv);if(rr>1.||a.pos.z>textureLoad(occlusion,vec2i(a.pos.xy),0)+.001){discard;}
 return sqrt(1.-rr)*.002;
}
fn waterHeight(p:vec2i,z:f32)->f32{
 var s=0.;var w=0.;
 for(var y=-2;y<=2;y++){for(var x=-2;x<=2;x++){
   let q=textureLoad(liquidZ,p+vec2i(x,y),0);
   let k=max(0.,1.-abs(q-z)*150.)*f32(10-x*x-y*y);
   s+=k*(q-z);w+=k;
 }}
 return s/max(1.,w);
}
fn waterColor(p:vec2i)->vec4f{
 if(f.extra.w<=0.){return textureLoad(behind,p,0);}
 let z=textureLoad(liquidZ,p,0);
 if(z>=.999){return textureLoad(behind,p,0);}
 let x=vec2i(2,0);let y=vec2i(0,2);
 let grad=vec2f(waterHeight(p+x,z)-waterHeight(p-x,z),waterHeight(p+y,z)-waterHeight(p-y,z));
 let n=normalize(vec3f(-grad*680.*f.back.w/f.size.y,1.));
 let depth=textureLoad(thickness,p,0).r;
 let coord=clamp(p+vec2i(n.xy*(6.+min(.08,depth)*1300.)),vec2i(0),vec2i(textureDimensions(behind))-1);
 let transmission=textureLoad(behind,coord,0).rgb*exp(-vec3f(5.,2.4,1.)*depth);
 let fresnel=.024+.96*pow(1.-n.z,5.);
 let reflection=reflect(vec3f(0,0,-1),n);
 let shine=pow(max(0.,dot(reflection,normalize(vec3f(-.65,-.76,.43)))),18.);
 return vec4f(mix(transmission,vec3f(.52,.57,.62),fresnel)+shine*.87,1.);
}
@fragment fn refractWater(a:Quad)->@location(0) vec4f{
 return waterColor(vec2i(a.pos.xy));
}
