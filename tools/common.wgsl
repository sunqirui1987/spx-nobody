struct Frame {
 right:vec4f, up:vec4f, back:vec4f, key:vec4f, fill:vec4f, rim:vec4f,
 ages:vec4f, grab:vec4f, pull:vec4f, other:vec4f, tug:vec4f, aim:vec4f,
 skin:vec4f, gaze:vec4f, eyeR:vec4f, eyeL:vec4f, wet:vec4f, air:vec4f,
 size:vec4f, extra:vec4f, design:vec4f, groom:vec4f, style:vec4f, finish:vec4f, expression:vec4f, chart:vec4f
}
struct Rest { p:array<vec4f,4>, n:array<vec4f,4>, base:vec4f, mask:vec4f }
struct Point { p:vec4f, n:vec4f, base:vec4f, mask:vec4f }
@group(0) @binding(0) var<uniform> f:Frame;
@group(0) @binding(1) var<storage,read> rest:array<Rest>;
@group(0) @binding(2) var<storage,read_write> moved:array<Point>;
@group(0) @binding(3) var<storage,read> points:array<Point>;

fn sq(v:vec2f)->f32 {return dot(v,v);}
fn random(p:vec2f)->f32 {
 let q=fract(vec3f(p.xyx)*vec3f(.1031,.11369,.13787));
 let r=q+dot(q,q.yzx+19.19);
 return fract((r.x+r.y)*r.z);
}
fn noise(p:vec2f)->f32 {
 let q=floor(p);let a=smoothstep(vec2f(0),vec2f(1),fract(p));
 return mix(mix(random(q),random(q+vec2f(1,0)),a.x),mix(random(q+vec2f(0,1)),random(q+1),a.x),a.y);
}
fn blend(a:array<vec4f,4>)->vec3f {
 return (a[0]*f.ages.x+a[1]*f.ages.y+a[2]*f.ages.z+a[3]*f.ages.w).xyz;
}
// A widow's peak with recessed temples, in adult rest space.
fn frontHairline(p:vec3f)->f32{
 let q=abs(p.x-.002);
 return select(.085,.0805,f.chart.y>0.)+.0065*smoothstep(.0,.025,q)-.024*smoothstep(.039,.067,q)+.0008*sin(234.*p.x)+.00035*sin(822.*p.x);
}
fn eye(p:vec3f)->vec3f {return select(f.eyeL.xyz,f.eyeR.xyz,p.x>0.);}
// The whole part of eyeL.w enables emission; the fractional part holds dampness.
// After emission stops, only the negative dampness remains.
fn rainWetness()->f32 {return select(-f.eyeL.w,fract(f.eyeL.w),f.eyeL.w>=1.)/.75;}
const center=vec2f(400,360);
fn project(p:vec3f)->vec4f{
 let v=p-vec3f(-.004,-.018,.03);
 let z=dot(v,f.back.xyz);
 let factor=1.-z/1.5;
 let xy=vec2f(dot(v,f.right.xyz),dot(v,f.up.xyz))*1870.12987*f.back.w;
 return vec4f((xy+factor*vec2f(f.right.w,-f.up.w))/f.size.zw,.5-z,factor);
}
fn screen(p:vec4f)->vec2f{return p.xy*f.size.xy-f.size.zw+center;}
fn lamp(pixel:vec2f)->f32 {
 let d=sq((pixel-f.aim.xy)/54.);
 return f.grab.w*(.84*exp(-d*d)+.22*exp(-.21*d));
}
@group(0) @binding(5) var occlusion:texture_depth_2d;
@group(0) @binding(6) var shadows:texture_depth_2d;

fn lightSpace(p:vec3f)->vec3f{
 let axis=normalize(cross(vec3f(0,1,0),f.key.xyz));
 let top=cross(f.key.xyz,axis);
 let q=p-vec3f(0,-.028,.025);
 return vec3f(dot(q,axis)*4.6,dot(q,top)*4.6,.5-dot(q,f.key.xyz));
}
@vertex fn sunDepth(@builtin(vertex_index) i:u32)->@builtin(position) vec4f{
 return vec4f(lightSpace(points[i].p.xyz),1.);
}
@vertex fn viewDepth(@builtin(vertex_index) i:u32)->@builtin(position) vec4f{
 return project(points[i].p.xyz);
}
fn visibility(p:vec3f,n:vec3f)->f32{
 let q=lightSpace(p+n*.0012);
 let uv=q.xy*vec2f(.5,-.5)+.5;
 if(any(uv<vec2f(0.01))||any(uv>vec2f(.99))){return 1.;}
 let centerUV=vec2i(uv*1024.);
 var loss=0.;
 for(var i=0;i<12;i++){
    let a=f32(i)*2.39996;
    let r=sqrt(f32(i))*.97;
    let z=textureLoad(shadows,centerUV+vec2i(round(r*vec2f(cos(a),sin(a)))),0);
    loss+=smoothstep(.0008,.004,q.z-z)*(1.-smoothstep(.009,.07,q.z-z));
 }
 return 1.-loss*(.54/12.);
}
fn ambient(pos:vec4f)->f32{
 let origin=vec2i(pos.xy);
 var sum=0.;
 for(var i=0;i<10;i++){
    let a=f32(i)*2.39996;
    let r=2.+f32(i)*1.47;
    let off=vec2i(round(vec2f(cos(a),sin(a))*r));
    let u=pos.z-textureLoad(occlusion,origin+off,0);
    let v=pos.z-textureLoad(occlusion,origin-off,0);
    let d=r*f.size.y/(3700.*f.back.w);
    sum+=smoothstep(.05*d,1.35*d,u+v)*(1.-smoothstep(.014,.035,max(u,v)));
 }
 return 1.-sum*.054;
}

struct Quad { @builtin(position) pos:vec4f,@location(0) uv:vec2f,@location(1) @interpolate(flat) id:u32 }
fn corner(i:u32)->vec2f {
 return vec2f(select(-1.,1.,(i&1u)!=0u),select(-1.,1.,i>=2u));
}
@vertex fn eyes(@builtin(vertex_index) i:u32,@builtin(instance_index) id:u32)->Quad{
 let e=select(f.eyeL.xyz,f.eyeR.xyz,id==0u);
 let q=corner(i);
 return Quad(project(e+.0135*(f.right.xyz*q.x+f.up.xyz*q.y)),q,id);
}
struct EyeOut { @location(0) col:vec4f, @builtin(frag_depth) depth:f32 }
@fragment fn eyePixel(a:Quad)->EyeOut{
 let e=select(f.eyeL.xyz,f.eyeR.xyz,a.id==0u);
 let dir=normalize(f.back.xyz+f.right.xyz*(f.gaze.x-.067*sign(e.x)*f.finish.x)+f.up.xyz*(f.gaze.y+.120*f.finish.x));
 let ray=normalize(-1.5*f.back.xyz+(screen(a.pos).x-400.-f.right.w)*f.right.xyz/(1870.13*f.back.w)+(360.-screen(a.pos).y+f.up.w)*f.up.xyz/(1870.13*f.back.w));
 let o=vec3f(-.004,-.018,.03)+1.5*f.back.xyz-e;
 let h=cross(o,ray);
 let scleralRadius=.01165+.00020*f.finish.x;
 let s=scleralRadius*scleralRadius-dot(h,h);
 if(s<0.){discard;}
 var x=o+ray*(-dot(o,ray)-sqrt(s));
 var n=normalize(x);
 let horizontal=normalize(cross(f.up.xyz,dir));let vertical=cross(dir,horizontal);
 // Conicoid cornea with 7.8 mm curvature, Q=-.2. Solve in metres.
 let co=o-dir*.0126;
 let z0=dot(co,dir);let dz=dot(ray,dir);
 let A=1.-.2*dz*dz;
 let B=dot(ray,co)+(.0078-.2*z0)*dz;
 let C=dot(co,co)+z0*(.0156-.2*z0);
 let disc=B*B-A*C;
 let cornea=o+ray*((-B-sqrt(max(0.,disc)))/A);
 let front=dot(cornea,dir);
 let hasCornea=disc>0. && front>dot(x,dir) && front>.0095;
 if(hasCornea){x=cornea;n=normalize(x+dir*(.0078-.0126-.2*(front-.0126)));}
 let refracted=refract(ray,n,1./1.336);
 let sampleP=x+refracted*((.00937-dot(x,dir))/min(-.02,dot(refracted,dir)));
 let uv=vec2f(dot(sampleP,horizontal),dot(sampleP,vertical)*1.044)*1000.;
 let r=length(uv);let angle=atan2(uv.y,uv.x);
 let fibres=.74+.11*sin(147.*angle+sin(r*2.6))+.23*noise(vec2f(72.*angle,r));
 let iris=mix(vec3f(.39,.275,.154),vec3f(.279,.302,.269),smoothstep(2.,4.,r))*fibres*(1.-.57*smoothstep(4.7,5.8,r));
 var col=mix(vec3f(.022,.016,.015),mix(iris,iris*vec3f(.25,.16,.12),f.gaze.z),smoothstep(f.gaze.w-.09,f.gaze.w+.1,r));
 let softLight=max(0.,dot(n,f.key.xyz));
 let sclera=mix(vec3f(.663,.549,.505)*(.79+.18*softLight),vec3f(.856,.796,.773)*(.89+.10*softLight),f.finish.x);
 let limbus=select(smoothstep(5.52,6.0,r),smoothstep(4.95,6.24,r),f.chart.y>0.);
 col=mix(col,sclera,select(1.,limbus,hasCornea));
 let lid=.91-.58*smoothstep(-.001,.0042,x.y)-.26*smoothstep(.004,.010,abs(dot(x,horizontal)));
 col*=mix(lid,.96,f.finish.x*.82);
 col+=f.finish.x*(1.-smoothstep(4.4,5.8,r))*vec3f(.011,.010,.012);
 var glint=exp(-sq((uv-vec2f(-1.45,1.0))*.96));
 if(f.chart.y>0.){
   let upper=smoothstep(-.0004,.0048,x.y);
   let corner=smoothstep(.005,.011,abs(dot(x,horizontal)));
   col*=1.17-.46*upper-.33*corner;
   glint=1.-smoothstep(.36,1.06,length(uv-vec2f(-1.36,1.18)));
   glint+=.55*exp(-sq((uv-vec2f(1.83,-1.01))*2.2));
 }
 col+=vec3f(.92,.95,1.)*glint*f.finish.x;
 let reflection=reflect(ray,n);
 let tangent=normalize(cross(vec3f(0,1,0),f.key.xyz));
 let height=cross(f.key.xyz,tangent);
 let lightPlane=reflection/max(.03,dot(reflection,f.key.xyz));
 let box=abs(vec2f(dot(tangent,lightPlane),dot(height,lightPlane)))*vec2f(2.08,1.24);
 let catchlight=(1.-smoothstep(.85,1.05,max(box.x,box.y)))*smoothstep(.0,.004,x.y+.001);
 let fresnel=.021+.979*pow(1.-max(0.,dot(n,-ray)),5.);
 col+=vec3f(.93,.946,1.)*(catchlight*(.43-.35*f.finish.x)+fresnel*(.22+.19*dot(n,f.up.xyz)))+.08*pow(max(0.,dot(reflection,f.fill.xyz)),12.);
 let lidColor=vec3f(.66,.428,.35)*(.7+.32*max(0.,dot(n,f.key.xyz)));
 let edge=.0048-f.rim.w*.009;
 col=mix(col,lidColor*(1.-.62*exp(-abs(x.y-edge)*2700.)),smoothstep(edge-.0003,edge+.0001,x.y)*smoothstep(.0,.16,f.rim.w));
 let clip=project(e+x);
 return EyeOut(vec4f(col,1.),clip.z/clip.w);
}
@vertex fn background(@builtin(vertex_index) i:u32)->Quad{
 let q=corner(i);return Quad(vec4f(q,.999,1),q,0u);
}
@fragment fn backdrop(a:Quad)->@location(0) vec4f{
 let glow=exp(-sq((a.uv-vec2f(.52,-.25))*vec2f(.94,1.28)));
 return vec4f(vec3f(.096,.099,.105)+glow*vec3f(.077,.078,.084)+.043*lamp(screen(a.pos)),1.);
}
@vertex fn particle(@builtin(vertex_index) i:u32,@builtin(instance_index) id:u32)->Quad{
 let q=corner(i);let k=f32(id);
 let a=random(vec2f(k,3));let b=random(vec2f(k,9));let t=f.key.w;
 var pos=vec2f(0);var r=vec2f(0);var kind=0u;
 if(k<128.){
    let d=fract(t*.82+a);
    let mouth=project(vec3f(0,-.048,.093));
    pos=mouth.xy/mouth.w*f.size.zw*vec2f(1,-1)+center+vec2f((b-.5)*96.*d,-95.*d);
    r=vec2f(8.+25.*d)*f.wet.w;kind=2u;
 }else{
    pos=vec2f(400.+f.size.z*(2.*a-1.)+18.*sin(t*2.+a*32.),360.+(f.size.w+20.)*(2.*fract(b+t*(.09+.17*a))-1.));
    r=vec2f(.6+1.4*b);
 }
 let push=pos-f.aim.xy;
 pos+=push*f.pull.w*exp(-sq(push/147.))*.85;
 return Quad(vec4f((pos+r*q-center)/f.size.zw*vec2f(1,-1),.001,1),q,kind);
}
@fragment fn fleck(a:Quad)->@location(0) vec4f{
 let mask=1.-smoothstep(.18,1.,dot(a.uv,a.uv));
 if(a.id==2u){return vec4f(.83,.9,.98,mask*.012*f.wet.w);}
 return vec4f(.9,.94,1.,.84*mask);
}
fn surfaceDepth(uv:vec2i)->f32 {
 let depth=textureLoad(occlusion,uv,0);
 return (.5-depth)/(1.-depth/1.5);
}
