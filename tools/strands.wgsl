struct Follicle { triangle:vec4u, root:vec4u, shaft:vec4u }
@group(0) @binding(4) var<storage,read> follicles:array<Follicle>;
@group(0) @binding(24) var<storage,read_write> layers:array<atomic<u32>>;
@group(0) @binding(25) var<storage,read> strands:array<u32>;
fn pixel(p:vec3f)->vec3f{
 let q=project(p);return vec3f((q.xy/q.w*vec2f(1,-1)+1.)*f.size.zw/f.size.xy,q.z/q.w);
}
fn cover(a:vec3f,b:vec3f,r:f32,lum:f32,opacity:f32){
 let vertical=abs(b.y-a.y)>abs(b.x-a.x);
 let first=select(a.yx,a.xy,vertical);
 let last=select(b.yx,b.xy,vertical);
 let v=last-first;let L=max(.00001,length(v));
 // Only visit pixel centres inside the exact support of the coverage filter.
 let width=vec2f(.5+max(.5,r));let dim=vec2i(textureDimensions(occlusion));
 let low=max(vec2i(0),vec2i(ceil(min(first,last)-width-.5)));
 let high=min(select(dim.yx,dim,vertical)-1,vec2i(floor(max(first,last)+width-.5)));
 for(var y=low.y;y<=high.y;y++){
  var start=low.x;var stop=high.x;
  if(abs(v.y)>2.){
    let x0=first.x+(f32(y)+.5-first.y)*v.x/v.y;
    let extent=(max(.5,r)+.5)*L/abs(v.y);
    start=max(start,i32(ceil(x0-extent-.5)));
    stop=min(stop,i32(floor(x0+extent-.5)));
  }
  for(var x=start;x<=stop;x++){
  let p=select(vec2i(y,x),vec2i(x,y),vertical);let d=vec2f(f32(x),f32(y))+.5-first;
  let t=clamp(dot(d,v)/(L*L),0.,1.);
  let dd=sq(d-t*v);if(dd>=width.x*width.x){continue;}
  let e=sqrt(dd);
  let alpha=opacity*min(1.,2.*r)*clamp(.5+max(r,.5)-e,0.,1.)*min(1.,L);
  if(alpha<.002){continue;}
  let z=mix(a.z,b.z,t);
  if(z>textureLoad(occlusion,p,0)+.00026){continue;}
  let base=u32((p.x+p.y*dim.x)*5);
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
// Fill the swept-back front with short tapered hairs attached to the moving
// scalp. Seed offsets are in a local tangent plane, so the roots follow a grab.
fn fringeHair(i:u32){
 let a=points[i];
 let p=a.p.xyz;
 if(p.y<.064 || p.z<.027 || abs(p.x)>.071 || p.y>.118){return;}
 let n=normalize(a.n.xyz);
 let side=normalize(cross(vec3f(0.,1.,0.),n));
 let along=cross(n,side);
 let amount=smoothstep(.002,.010,f.finish.y)*smoothstep(.025,.054,p.z)*(1.-f.ages.w)*(1.-f.ages.x);
 if(amount<.005){return;}
 let wet=rainWetness();
 for(var k=0u;k<4u;k++){
  let id=vec2f(f32(i),f32(k));
  let seed=random(id+.68);
  let root=p+side*((random(id+17.)-.5)*.0038)+along*((random(id+33.)-.5)*.0036);
  let density=smoothstep(-.003,.004,root.y-frontHairline(root)+.004*(seed-.5))*amount;
  if(density<.01){continue;}
  let lock=sin(root.x*435.+root.y*97.);
  let len=(.017+.020*seed+.003*lock)*(.8+.23*density);
  let dir=along+side*(.28+lock*.095+root.x*2.1+.10*(seed-.5));
  let lift=1.-wet*.36;
  let bend=f.pull.w*exp(-sq((pixel(root).xy*f.size.xy-f.size.zw+center-f.aim.xy)/145.));
  let wind=(root.x*7.*f.right.xyz+f.up.xyz*.29)*bend;
  var prev=pixel(root);
  for(var j=1u;j<=3u;j++){
   let u=f32(j)/3.;
   let tip=root+len*u*(dir+n*(.32*lift-.34*u)+wind*u);
   let next=pixel(tip);
   let radius=.000048*1870.13*f.back.w/f.size.y*(1.-.68*u*u);
   var satin=.053+.107*seed+.018*lock+.043*sin(5.*u+seed)+.24*(1.-f.air.w)+.14*f.ages.w;
   if(f.chart.y>0.){
     let highlight=pow(max(0.,1.-sq(vec2f((u-.5)*1.85+.32*lock,0.))),6.);
     satin=satin*.65+.21*highlight*seed*seed;
   }
   cover(prev,next,radius,satin*(1.-.27*wet),density);
   prev=next;
  }
 }
}
@compute @workgroup_size(64) fn comb(@builtin(global_invocation_id) id:vec3u){
 let i=id.x;if(i>=arrayLength(&follicles)){return;}
 if(i<196608u && f.groom.x>.01){styleHair(i);}
 if(i<165855u && f.finish.y>.002 && f.groom.x<=.01){fringeHair(i);}
 let hair=follicles[i];let t=hair.triangle;let kind=t.w&127u;
 let young=f.ages.x+f.ages.y;let extra=(t.w&128u)!=0u;
 var opacity=select(1.,young,extra);
 if(kind==1u){opacity*=smoothstep(10.,22.,f.fill.w)*select(1.-.78*young,1.,extra);}
 if(kind==2u){opacity*=mix(.69,.14,f.ages.x)*mix(1.,.63,f.ages.y);}
 if(kind==1u){opacity*=mix(.63,.19,f.ages.w)*f.groom.y;}
 if(kind==2u){opacity*=f.groom.w;}
 if(f.chart.y>0. && (kind==3u || kind==4u)){opacity*=.54;}
 if(opacity<.001){return;}
 let a=points[t.x];let b=points[t.y];let c=points[t.z];
 let uv=unpack2x16unorm(hair.root.x);let w=vec3f(1.-uv.x-uv.y,uv);
 let p=a.p.xyz*w.x+b.p.xyz*w.y+c.p.xyz*w.z;
 if(kind==0u && f.groom.x<=.01){opacity*=1.-smoothstep(.003,.01,f.finish.y)*smoothstep(.066,.085,p.z)*(1.-smoothstep(.001,.015,p.y-frontHairline(p)));}
 if(kind==0u && f.groom.x>.01){opacity*=.71*(1.-smoothstep(.064,.083,p.z));}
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
 var wet=rainWetness();
 if(wet>0.){wet*=smoothstep(.24,.83,noise(p.xz*81.+p.y*33.));}
 if(size.x<=0.||size.y<=0.){return;}
 let lengthM=.001*size.x*select(1.,1.+young*select(.53,.06,extra)+abs(f.style.x)*47.*smoothstep(.05,.1,p.y),kind==0u);
 var radius=size.y*.000001*1870.13*f.back.w/f.size.y;
 let mouse=(pixel(p).xy*f.size.xy-f.size.zw+center-f.aim.xy);
 let gust=exp(-sq(mouse/134.))*f.pull.w;
 let wind=(mouse.x*f.right.xyz-mouse.y*f.up.xyz)*.028+n*.68*sin(f.key.w*23.+seed*33.);
 let pigment=mix(max(0.,dye.x),.02,.76*f.ages.w);
 let melanin=mix(pigment,max(.27,pigment),young)+f.air.w*(1.-f.ages.w);
 let pale=1.-smoothstep(.01,.14,melanin);
 let base=((.056+.69*exp(-melanin*10.))*(.74+.58*seed)+young*.031)*(1.-.44*wet);
 let light=.39+f.finish.y*35.*smoothstep(.07,.12,p.y)+.87*max(0.,dot(n,f.key.xyz))+1.06*max(0.,dot(n,f.rim.xyz))+lamp(mouse+f.aim.xy);
 if(kind==0u){
   let thinning=smoothstep(.064,.109,p.y);
   radius*=1.+.95*smoothstep(.003,.018,f.finish.y)*thinning;
   opacity*=(1.-f.ages.w*.96*thinning)*(1.-.30*f.ages.z*thinning);
 }
 let count=(t.w>>8u)&255u;
 var prev=pixel(p);
 for(var k=1u;k<count;k++){
  let u=f32(k)/f32(count-1u);let h=lengthM*u;
  let theta=angle.x+.5*curve.x*h;let phi=.5*curve.y*h;
  let dir=tangent*(cos(theta)*cos(phi))+side*sin(phi)+n*sin(theta);
  var q=p+h*(dir+wind*(gust*u*.42)-vec3f(0,.26*wet*u,0))+n*angle.y*.001*u;
  if(kind==0u && f.finish.y>0.){
    let lift=f.finish.y*smoothstep(.053,.108,p.y)*u*(.52+.84*seed+.12*sin(234.*p.x));
    let tuft=sin(487.*p.x+82.*p.z)+.32*sin(1104.*p.x);
    q+=lift*vec3f(.12+.18*tuft+.12*sin(seed*31.),.75+.14*tuft,-.65-.56*u);
    q.z+=.002*u*tuft*smoothstep(.07,.105,p.y);
    q.x+=.21*lift*sign(p.x)*smoothstep(.026,.064,abs(p.x));
  }
  let next=pixel(q);
  let style=smoothstep(0.,.015,f.finish.y);
  var shaft=dir;
  if(style>0.){shaft=normalize(mix(dir,normalize(q-p),.35*style));}
  let axis=dot(shaft,normalize(f.back.xyz+f.key.xyz));
  let spec=pow(max(0.,1.-axis*axis),17.)*(.27+.73*seed);
  let sheen=pow(max(0.,1.-pow(abs(dot(shaft,normalize(f.back.xyz+f.rim.xyz))),2.)),22.);
  cover(prev,next,radius*(1.-.6*u*u),light*(base+(.32-.11*style+.38*wet)*spec+(.11-.035*style+.14*wet)*sheen+.13*pale*(1.-.55*wet)),opacity);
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
 let tint=select(vec3f(.84,.96,1.11),vec3f(.81,.80,.84),f.chart.y>0.);
 return EyeOut(vec4f(mix(vec3f(1.066,1.,.93),tint,max(smoothstep(.05,.18,f.groom.x),f.air.w))*value/max(.001,alpha),alpha),1.-f32(front>>16u)/65535.-.0003);
}

// Additional guide fibres follow the crown, then fall around the ear and
// curl inward at the tips. Distances use the same metres as the head mesh.
fn styleHair(index:u32){
 let i=index%8192u;let begin=index/8192u;
 let seed=random(vec2f(f32(i),1.73));
 let layer=random(vec2f(f32(i),6.91));
 let side=select(-1.,1.,(i&1u)==0u);
 let a=f32(i/2u)/4096.;
 let phi=3.145*a;
 let front=1.-smoothstep(.53,1.50,phi);
 let fringe=select(0.,1.,phi+.12*layer<f.style.y*.74);
 let crown=vec3f(.098+.011*layer,.132+.010*layer,.120+.011*layer);

 let tips=.916+.063*layer+.04*seed+.021*sin(31.*phi);
 let finish=f.groom.x*tips;
 let wet=rainWetness();
 let gust=f.pull.w*exp(-sq((pixel(vec3f(.08*side,0.,0.)).xy*f.size.xy-f.size.zw+center-f.aim.xy)/150.));
 let tint=(.19-.135*f.air.w)*(.53+1.35*seed);
 var prev=vec3f(0);
 for(var j=begin;j<=begin+1u;j++){
   let u=f32(j)/24.;
   let bend=mix(1.48,1.08+.056*seed+.09*side+.08*sin(7.*phi),fringe);
   let t=min(bend,u*mix(2.7,bend,fringe)+.03*layer*sin(4.*u)+.065*seed*sin(3.*u));
   let fall=max(0.,u-.55)*1.77*finish*(1.-fringe);
   let part=f.style.x*(1.-smoothstep(0.,1.25,t))-side*(.003*seed)*max(0.,1.-t*2.);
   let sector=1.006-2.64*a+.097*(layer-.5)+.062*(seed-.5)-.10*side*front*sin(2.*t);
   let wave=.081*f.style.z*sin(8.*u+13.*phi+layer);
   let width=mix(.70+.08*layer,1.,smoothstep(.0,.74,phi));
   let arc=sin(t+wave);
   let crownZ=cos(t)*.35+.65;
   var pos=vec3f(side*arc*width*crown.x,cos(t)*cos(sector)*crown.y,crownZ*sin(sector)*crown.z);
   pos.z+=.010*(1.-smoothstep(.1,.9,t))*front;
   if(fringe>.5){
     let angle=phi+u*(.53+side*.18)+wave+.03*(seed-.5);
     pos=crown*vec3f(side*sin(t)*sin(angle),cos(t),sin(t)*cos(angle));
   }
   pos+=vec3f(part,.008-fall,-.004);
   pos.y+=.013*front*sin(3.*t)+.008*front*sin(6.*t+side)*sin(2.*t);
   pos.z+=front*(.012*layer-.013)*exp(-3.*t);
   pos.x+=side*(layer-.5)*.030*smoothstep(.03,.2,fall);
   pos.x+=side*(.011*f.style.z*sin(51.*fall+phi)+.035*smoothstep(.12,.215,fall)-.009*smoothstep(.77,1.,u)*(1.-fringe)-.004*wet*u);
   pos.z+=.012*front*sin(27.*fall)+.004*sin(7.*u+phi*5.)*layer;
   pos.z+=.009*front*fringe*smoothstep(.4,1.,u);
   pos*=1.-.105*f.ages.x;
   pos+=gust*u*u*(side*f.right.xyz*.04+f.up.xyz*.008*sin(16.*f.key.w+12.*a));
   let cur=pixel(pos);
   if(j>begin){
     let n=normalize(vec3f(pos.x,max(0.,pos.y),pos.z));
     let beam=.38+.70*max(0.,dot(n,f.key.xyz))+.54*max(0.,dot(n,f.rim.xyz))+lamp(cur.xy*f.size.xy-f.size.zw+center);
     let shine=.23*exp(-pow(abs(t-.68-.27*sin(4.*phi)-.23*layer-.14*side)/.34,2.))*(.4+seed);
     let radius=(.000094+.000066*layer)*(1.-.72*pow(u,6.))*1870.13*f.back.w/f.size.y;
     cover(prev,cur,radius,(tint+shine)*beam*(1.-wet*.33),.92);
   }
   prev=cur;
 }
}
