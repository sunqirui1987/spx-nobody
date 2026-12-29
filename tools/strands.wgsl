struct Follicle { triangle:vec4u, root:vec4u, shaft:vec4u }
@group(0) @binding(4) var<storage,read> follicles:array<Follicle>;
@group(0) @binding(24) var<storage,read_write> layers:array<atomic<u32>>;
@group(0) @binding(25) var<storage,read> strands:array<u32>;
fn pixel(p:vec3f)->vec3f{
 let q=project(p);return vec3f((q.xy/q.w*vec2f(1,-1)+1.)*f.size.zw/f.size.xy,q.z/q.w);
}
fn cover(a:vec3f,b:vec3f,r:f32,lum:f32,opacity:f32){
 let v=b.xy-a.xy;let L=max(.00001,length(v));
 let width=vec2f(r+.65);let dim=vec2i(textureDimensions(occlusion));
 let low=max(vec2i(0),vec2i(floor(min(a.xy,b.xy)-width)));
 let high=min(dim-1,vec2i(ceil(max(a.xy,b.xy)+width)));
 for(var y=low.y;y<=high.y;y++){for(var x=low.x;x<=high.x;x++){
  let p=vec2i(x,y);let d=vec2f(p)+.5-a.xy;
  let t=clamp(dot(d,v)/(L*L),0.,1.);
  let e=length(d-t*v);
  let alpha=opacity*min(1.,2.*r)*clamp(.5+max(r,.5)-e,0.,1.)*min(1.,L);
  if(alpha<.002){continue;}
  let z=mix(a.z,b.z,t);
  if(z>textureLoad(occlusion,p,0)+.00026){continue;}
  let base=u32((x+y*dim.x)*5);
  var sample=(u32(saturate(1.-z)*65535.)<<16u)|(u32(255.*saturate(lum))<<8u)|u32(255.*alpha+.5);
  // Atomic insertion keeps the nearest three samples independent of scheduling.
  for(var j=0u;j<3u;j++){
    let displaced=atomicMax(&layers[base+j],sample);
    sample=min(displaced,sample);if(sample==0u){break;}
  }
  // Sum optical thickness below the three resolved intersections. A dense
  // lock may contain hundreds of individually subpixel fibres.
  if(sample!=0u){
    let k=sample&255u;
    atomicAdd(&layers[base+3u],k);
    atomicAdd(&layers[base+4u],k*((sample>>8u)&255u));
  }
 }}
}
@compute @workgroup_size(64) fn comb(@builtin(global_invocation_id) id:vec3u){
 let i=id.x;if(i>=arrayLength(&follicles)){return;}
 let hair=follicles[i];let t=hair.triangle;let kind=t.w&127u;
 let young=f.ages.x+f.ages.y;let extra=(t.w&128u)!=0u;
 var opacity=select(1.,young,extra);
 if(kind==1u){opacity*=smoothstep(10.,22.,f.fill.w)*select(1.-.78*young,1.,extra);}
 if(kind==2u){opacity*=mix(.69,.14,f.ages.x)*mix(1.,.63,f.ages.y);}
 if(kind==1u){opacity*=mix(.63,.19,f.ages.w);}
 if(opacity<.001){return;}
 let a=points[t.x];let b=points[t.y];let c=points[t.z];
 let uv=unpack2x16unorm(hair.root.x);let w=vec3f(1.-uv.x-uv.y,uv);
 let p=a.p.xyz*w.x+b.p.xyz*w.y+c.p.xyz*w.z;
 let n=normalize(a.n.xyz*w.x+b.n.xyz*w.y+c.n.xyz*w.z);
 let slope=unpack2x16snorm(hair.root.y);
 let angle=unpack2x16float(hair.root.z);
 let size=unpack2x16float(hair.root.w);
 let curve=unpack2x16float(hair.shaft.x);
 let dye=unpack2x16float(hair.shaft.y);
 let along=(b.p.xyz-a.p.xyz)*slope.x+(c.p.xyz-a.p.xyz)*slope.y;
 let tangent=normalize(along-n*dot(n,along));
 let side=cross(n,tangent);
 let seed=f32(t.w>>16u)/65535.;
 let wet=rainWetness()*smoothstep(.24,.83,noise(p.xz*81.+p.y*33.));
 if(size.x<=0.||size.y<=0.){return;}
 let lengthM=.001*size.x*select(1.,1.+young*select(.53,.06,extra),kind==0u);
 var radius=size.y*.000001*1870.13*f.back.w/f.size.y;
 let mouse=(pixel(p).xy*f.size.xy-f.size.zw+center-f.aim.xy);
 let gust=exp(-sq(mouse/134.))*f.pull.w;
 let wind=(mouse.x*f.right.xyz-mouse.y*f.up.xyz)*.028+n*.68*sin(f.key.w*23.+seed*33.);
 let pigment=mix(max(0.,dye.x),.02,.76*f.ages.w);
 let melanin=mix(pigment,max(.27,pigment),young);
 let pale=1.-smoothstep(.01,.14,melanin);
 let base=((.056+.69*exp(-melanin*10.))*(.74+.58*seed)+young*.031)*(1.-.44*wet);
 let light=.39+.87*max(0.,dot(n,f.key.xyz))+1.06*max(0.,dot(n,f.rim.xyz))+lamp(mouse+f.aim.xy);
 if(kind==0u){
   let thinning=smoothstep(.064,.109,p.y);
   opacity*=(1.-f.ages.w*.96*thinning)*(1.-.30*f.ages.z*thinning);
 }
 let count=(t.w>>8u)&255u;
 var prev=pixel(p);
 for(var k=1u;k<count;k++){
  let u=f32(k)/f32(count-1u);let h=lengthM*u;
  let theta=angle.x+.5*curve.x*h;let phi=.5*curve.y*h;
  let dir=tangent*(cos(theta)*cos(phi))+side*sin(phi)+n*sin(theta);
  let q=p+h*(dir+wind*(gust*u*.42)-vec3f(0,.26*wet*u,0))+n*angle.y*.001*u;
  let next=pixel(q);
  let axis=dot(dir,normalize(f.back.xyz+f.key.xyz));
  let spec=pow(max(0.,1.-axis*axis),17.)*(.27+.73*seed);
  let sheen=pow(max(0.,1.-pow(abs(dot(dir,normalize(f.back.xyz+f.rim.xyz))),2.)),22.);
  cover(prev,next,radius*(1.-.6*u*u),light*(base+(.32+.38*wet)*spec+(.11+.14*wet)*sheen+.13*pale*(1.-.55*wet)),opacity);
  prev=next;
 }
}
@fragment fn compositeHair(a:Quad)->EyeOut{
 let p=vec2u(a.pos.xy);let k=5u*(p.x+p.y*u32(round(2.*f.size.z/f.size.x)));
 let front=strands[k];if(front==0u){discard;}
 var value=0.;var alpha=0.;
 for(var j=0u;j<3u;j++){
  let s=strands[k+j];let opacity=(1.-alpha)*f32(s&255u)/255.;
  value+=opacity*f32((s>>8u)&255u)/255.;alpha+=opacity;
 }
 let weight=f32(strands[k+3u]);
 let tail=(1.-alpha)*(1.-exp(-weight/255.));
 value+=tail*f32(strands[k+4u])/max(1.,weight*255.);alpha+=tail;
 return EyeOut(vec4f(vec3f(1.066,1.,.93)*value/max(.001,alpha),alpha),1.-f32(front>>16u)/65535.-.0003);
}
