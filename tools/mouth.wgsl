struct Oral { p:vec4f, n:vec4f, e:vec4f, span:vec4f }
@group(0) @binding(22) var<storage,read> oral:array<Oral>;
@group(0) @binding(23) var<storage,read> dentition:array<vec4f>;
fn dental(k:u32)->vec4f{
 return f.ages.x*dentition[k]+f.ages.y*dentition[66u+k]+f.ages.z*dentition[132u+k]+f.ages.w*dentition[198u+k];
}
struct Cavity { @builtin(position) pos:vec4f, @location(0) n:vec3f,@location(1) p:vec3f,@location(2) detail:vec4f,@location(3) @interpolate(flat) kind:u32 }
@vertex fn oralVertex(@builtin(vertex_index) i:u32)->Cavity{
 let v=oral[i];let k=u32(v.n.w);let j=v.p.w;
 var p=v.p.xyz;
 let age=dental(0u);
 if(k==0u){
  let tooth=u32(v.e.z);let c=dental(1u+2u*tooth);let root=dental(2u+2u*tooth);
  let delta=p-c.xyz;let h=dot(delta,root.xyz);
  let wear=1.-smoothstep(0.,max(.1,v.span.y),h);
  let tilt=dental(59u+tooth/4u)[tooth%4u]*v.e.x;
  // Round the incisal corners and let neighbouring crowns meet at
  // slightly different heights instead of exposing a straight cut edge.
  let edge=smoothstep(.42,.90,abs(v.e.x))*wear;
  p.y+=f.finish.z*(1.-j)*(.60*edge+.26*sin(v.e.z*4.6));
  p+=((c.w-1.)*(delta-h*root.xyz))+root.xyz*(root.w+tilt)*wear;
  if(c.w<.05){p=c.xyz+root.xyz*9.;}
 }else if(k==1u){
  p.y+=age.z*(1.-2.*j)*(1.-smoothstep(2.,9.,v.e.y));
 }else if(k==3u){
  let tip=smoothstep(45.,88.,p.z);
  p.y+=tip*(1.25*sin(f.key.w*2.8)+f.tug.w*3.);
  p.x+=tip*sin(f.key.w*1.2)*1.4;
 }
 // Follow the raised lip with the upper arcade, keeping the gums
 // and the crowns registered as one surface throughout the smile.
 let front=(1.-j)*smoothstep(55.,86.,p.z)*f.finish.z;
 p+=vec3f(0.,-4.1,6.6)*front;
 if(f.chart.y>0.){p.y+=3.7*front;}
 p.y+=2.5+mix(age.x,age.y,j);
 p*=.001;
 p+=vec3f(-.0003,.005,-.005)*f.ages.x+vec3f(0,-.001,.0025)*f.ages.w;
 p.x*=1.-.083*f.ages.x;
 p=mix(p,hinge(p),j);
 let n=normalize(mix(v.n.xyz,jawRotate(v.n.xyz),j));
 return Cavity(project(p),n,p,v.e,k);
}
@fragment fn oralPixel(a:Cavity)->@location(0) vec4f{
 let n=normalize(a.n);let p=a.p*1000.;let depth=smoothstep(48.,92.,p.z);
 let age=f.ages.z+.98*f.ages.w;let tooth=a.kind==0u;
 var color=vec3f(.46,.126,.108);
 if(tooth){
   let base=vec3f(.94,.915,.85)-vec3f(.05,.096,.147)*age;
   let stain=.06*noise(p.xy*1.4)+.16*smoothstep(5.,10.,a.detail.y);
   color=base-vec3f(.31,.67,.95)*stain;
 }else if(a.kind==3u){
   color=vec3f(.61,.236,.241)*(.8+.26*noise(p.xz*3.5));
 }else if(a.kind>3u){color*=.44;}
 var light=.24+.52*max(0.,dot(n,f.key.xyz))+.28*lamp(screen(a.pos));
 if(tooth){
   let edge=1.-smoothstep(.45,1.05,abs(a.detail.x));
   let corners=1.-smoothstep(10.,24.,abs(p.x));
   let enamel=vec3f(1.,.966,.918)*(.96+.04*noise(p.xy*1.2));
   color=mix(color,enamel,.72*f.finish.z);
   light+=.51*f.finish.z*corners*(.81+.19*edge);
   light*=1.-f.finish.z*(.32*(1.-corners)+.17*smoothstep(-55.,-50.,p.y));
 }
 if(f.chart.y>0.){
   // Shadow from the upper lip and adjacent crowns.
   let exposed=1.-smoothstep(9.,24.,abs(p.x));
   let tip=1.-smoothstep(0.,3.3,abs(a.detail.y));
   if(tooth){light+=tip*.10*exposed;}
   light*=select(.62,(.65+.35*exposed)*(.69+.36*smoothstep(0.,.31,1.-abs(a.detail.x))),tooth);
 }
 let shine=pow(max(0.,dot(n,normalize(f.key.xyz+f.back.xyz))),64.)*.34;
 return vec4f((light*color+shine)*(.13+.87*depth),1.);
}
