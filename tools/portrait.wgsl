struct Root { ids:vec4f, uv:vec4f }
@group(0) @binding(4) var<storage,read> roots:array<Root>;
fn pinch(p:vec3f, n:vec3f, at:vec3f, d:vec3f)->mat2x3f {
 let r=p-at;
 let a=max(0.,1.-dot(r,r)/.003364);
 let grad=-1783.59*a*a*r;
 // Inverse transpose of the local deformation, with a lower bound at folds.
 return mat2x3f(d*(a*a*a),-grad*dot(n,d)/max(.35,1.+dot(grad,d)));
}
@compute @workgroup_size(64) fn deform(@builtin(global_invocation_id) id:vec3u){
 let i=id.x;if(i>=arrayLength(&rest)){return;}
 let a=rest[i]; var p=blend(a.p); var n=normalize(blend(a.n));
 let time=f.key.w;
 let breath=sin(time*(1.66+f.air.y))*.0014;
 let h=smoothstep(-.16,-.06,p.y);
 let k=pinch(p,n,f.grab.xyz,f.pull.xyz);
 let j=pinch(p,n,f.other.xyz,f.tug.xyz);
 let press=length(k[0]+j[0]);
 if(a.base.w>=0.){
    let e=p-eye(p);
    let lid=(1.-smoothstep(.010,.018,abs(e.x)))*(1.-smoothstep(.004,.013,abs(e.y)))*smoothstep(.004,.009,e.z);
    let shut=f.rim.w*lid;
    p.y-=shut*(.0018+clamp(e.y*.77,-.005,.005));
    p.z+=shut*.0017;
    let jaw=(1.-smoothstep(.012,.039,abs(p.x)))*smoothstep(.048,.078,p.z)*smoothstep(.044,.054,-p.y);
    p.y-=jaw*(.008*f.tug.w+.001*f.air.y+.001*f.air.x*sin(37.*time));
    let brow=exp(-sq((e.xy-vec2f(0.,.022))*vec2f(45.,130.)))*smoothstep(.052,.076,p.z);
    p.y+=brow*(.0014*sin(.97*time)-.003*f.tug.w-.0018*f.pull.w);
    let smile=exp(-sq((vec2f(abs(p.x),p.y)-vec2f(.022,-.055))*vec2f(62.,85.)))*smoothstep(.045,.077,p.z);
    p.y+=smile*(.0026*max(0.,sin(.69*time))-.002*f.air.x);
    p+=k[0]+j[0];
    n=normalize(n+k[1]+j[1]);
 }else{
    p.z+=.0015*f.pull.w*sin(p.x*125.+time*22.);
 }
 p.y+=breath*(1.-.84*h);
 p.z+=breath*(1.-h);
 let material=select(select(0.,1.,a.base.w==12.),-1.,a.base.w<0.);
 moved[i]=Point(vec4f(p,press),vec4f(n,0),vec4f(a.base.rgb,material),a.mask);
}
struct Vary {
 @builtin(position) pos:vec4f, @location(0) p:vec4f, @location(1) n:vec3f,
 @location(2) color:vec4f,@location(3) mask:vec3f
}
@vertex fn skinVertex(@builtin(vertex_index) i:u32)->Vary{
 let v=points[i];
 return Vary(project(v.p.xyz),v.p,v.n.xyz,v.base,v.mask.xyz);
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
 let p=a.p.xyz;let px=screen(a.pos);let n=normalize(a.n);
 let tex=(p.xy+vec2f(.37,.14)*p.z)*1000.;
 let pores=random(floor(tex*4.5))-.5;
 let variation=noise(tex*.26)-.5;
 let age=f.ages.z+1.52*f.ages.w+.14*f.ages.y;
 let sun=f.key.xyz;let back=f.back.xyz;
 let key=max(0.,dot(n,sun));
 let rim=max(0.,dot(n,f.rim.xyz));
 let beam=lamp(px);
 let film=f.other.w*exp(-sq((p.xy-f.wet.xy+vec2f(0,(f.key.w-f.wet.z)*.019))/.073));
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
 let neck=smoothstep(.071,.139,-p.y)*smoothstep(.02,.064,p.z);
 let form=(1.-.38*neck)*(1.-.23*socket)*ambient(a.pos)*visibility(p,n);
 let fill=max(.0,.27+.73*dot(n,f.fill.xyz));
 let diffuse=vec3f(.064+.142*fill+.29*rim)+.99*max(vec3f(0),vec3f(.29,.23,.19)+vec3f(.71,.77,.81)*dot(n,sun));
 let halfV=normalize(sun+back);
 let damp=clamp(f.skin.w*.6+film+.16*f.air.z,0.,1.);
 let drop=bead(tex*.14+vec2f(0,f.key.w*(.066+film*.21)));
 let wetN=normalize(n+vec3f(drop.xy,0)*damp*.9);
 let gleam=pow(max(0.,dot(wetN,halfV)),38.)*(.052+.16*damp)+.29*rim*pow(max(0.,dot(n,normalize(back+f.rim.xyz))),54.);
 let mouth=a.color.w;
 let freckles=smoothstep(.68,.9,noise(tex*1.35))*(.054+.091*age);
 let lines=tex.y+1.3*sin(tex.x*.078)+.46*variation+noise(tex*.052)*1.28;
 let forehead=smoothstep(.043,.055,p.y)*(1.-smoothstep(.074,.094,p.y))*(1.-smoothstep(.029,.061,q))*smoothstep(.04,.065,p.z);
 let furrow=forehead*pow(.5+.5*sin(lines*.92),14.)*(.068+.17*noise(tex*.09));
 let corner=exp(-sq(vec2f((q-.054)*85.,(p.y-.017)*120.)))*pow(.5+.5*sin(3.*lines+tex.x*.47),7.)*.21;
 let folds=exp(-sq(vec2f((q-.031)*54.,(p.y-.004)*128.)))*smoothstep(.068,.08,p.z);
 let crease=pow(.5+.5*sin(lines*2.1+q*240.),6.)*folds;
 let cheeks=exp(-sq(vec2f((q-.031)*40.,(p.y+.026)*32.)))*smoothstep(.052,.075,p.z);
 let spots=smoothstep(.65,.84,noise(tex*.64))*(.062+.095*age)*cheeks;
 let grain=max(.32,1.+pores*(.055+.09*age)+variation*.17-age*(furrow+corner+.22*crease)-freckles-spots);
 let blush=exp(-sq(vec2f(q*68.,p.y*65.)))*f.skin.z;
 let blood=vec3f(1.+.1*f.skin.x+.14*blush-.06*f.skin.y,1.-.05*blush,1.+.09*f.skin.y);
 let albedo=a.color.rgb*blood*mix(vec3f(1),vec3f(.93,.75,.84),mouth);
 var rgb=sqrt(max(vec3f(0),albedo*(diffuse+vec3f(1.7,1.4,1.15)*beam)*form*shadow*grain+gleam*shadow))*vec3f(1.32,1.24,1.28);
 rgb+=vec3f(.085,.048,.02)*beam+min(.12,a.p.w*3.)*vec3f(.32,.64,.56);
 rgb+=damp*drop.z*(.52*exp(-sq((drop.xy-vec2f(-.34,.4))*4.))-.1*drop.y-.035);
 return vec4f(rgb,1.);
}

struct Paint { @builtin(position) pos:vec4f,@location(0) color:vec4f }
@fragment fn paint(a:Paint)->@location(0) vec4f{return a.color;}
@vertex fn strand(@builtin(instance_index) id:u32,@builtin(vertex_index) corner:u32)->Paint{
 let root=roots[id];let ids=vec3u(root.ids.xyz);
 let a=points[ids.x];let b=points[ids.y];let c=points[ids.z];
 let w=vec3f(1.-root.uv.x-root.uv.y,root.uv.xy);
 let p=a.p.xyz*w.x+b.p.xyz*w.y+c.p.xyz*w.z;
 let n=normalize(a.n.xyz*w.x+b.n.xyz*w.y+c.n.xyz*w.z);
 let kind=i32(root.ids.w);let seed=root.uv.w;let young=f.ages.x+f.ages.y;
 var len=root.uv.z;
 var d=vec3f(-.46+young,-.84,-1.22);var tilt=.28; var alpha=.17;
 let grey=mix(step(seed,.35)*(1.-young),1.,.88*f.ages.w);
 var base=(.088+.13*seed+grey*(.28+.25*seed))*(1.-.27*young);
 if(kind==0){
    len*=1.+young*.68;
    alpha*=1.-.96*f.ages.w*smoothstep(.05,.105,p.y);
 }else if(kind==1){
    d=vec3f(p.x*9.,-1.,.08);tilt=.53;
    alpha*=.36*(1.-f.ages.x)*(.42+.58*(1.-f.ages.y))*(1.-.65*f.ages.w);
    len*=1.-.64*f.ages.w;
 }else if(kind==2){
    d=vec3f(sign(p.x),.32-10.*(abs(p.x)-.028),0.);
    alpha=.087-.055*f.ages.x;base*=.9;
 }else{
    d=vec3f(0,select(-1.,1.,kind==3),1.);tilt=.95;base=.073;alpha=.14;
 }
 let start=project(p);
 let delta=(start.xy/start.w*f.size.zw*vec2f(1,-1)+center-f.aim.xy);
 let wind=f.pull.w*exp(-sq(delta/134.));
 d+=.76*(vec3f(seed,fract(seed*153.),fract(seed*41.))-.5);
 d+=wind*(f.right.xyz*delta.x-f.up.xyz*delta.y)*.035+wind*n*.6*sin(f.key.w*22.+seed*15.);
 let dir=normalize(d-n*dot(n,d)+n*tilt);
 let end=project(p+dir*len);
 let tangent=(end.xy/end.w-start.xy/start.w)*f.size.zw;
 let side=vec2f(-tangent.y,tangent.x)*inverseSqrt(dot(tangent,tangent)+.00001);
 var pos=select(start,end,corner==2u);
 let r=select(select(-1.,1.,corner==1u),0.,corner==2u);
 pos=vec4f(pos.xy+side*r*max(.57,.12*f.back.w)*pos.w/f.size.zw,pos.z-.00038,pos.w);
 let light=.42+.69*max(0.,dot(n,f.key.xyz))+.85*max(0.,dot(n,f.rim.xyz))+lamp(delta+f.aim.xy);
 return Paint(pos,vec4f(vec3f(1.09,.976,.87)*light*base, min(.91,alpha*sqrt(f.back.w))));
}
// A short burst travels toward the surface. On contact the depth gradient
// steers runoff around the nose and cheeks, and the droplet stays in world
// coordinates when the viewer moves the camera.
struct Drop { p:vec4f, v:vec4f }
@group(0) @binding(7) var<storage,read_write> water:array<Drop>;
@group(0) @binding(8) var<storage,read> drops:array<Drop>;
@compute @workgroup_size(64) fn splash(@builtin(global_invocation_id) id:vec3u){
 let i=id.x;let k=f32(i);
 let dt=min(f.extra.x,.04);
 let seed=vec2f(k,f.extra.y);
 let a=random(seed);let b=random(seed+8.);
 var d=water[i];
 if(f.extra.z>0.){
    let angle=b*6.283185;
    let targetXY=f.aim.xy+sqrt(a)*vec2f(cos(angle),sin(angle))*115.;
    let offset=(targetXY-center-vec2f(f.right.w,f.up.w))/1870.13/f.back.w;
    let focus=vec3f(-.004,-.018,.03);
    let hit=focus+f.right.xyz*offset.x-f.up.xyz*offset.y;
    let origin=focus+f.back.xyz*.315-f.up.xyz*.105+f.right.xyz*.077;
    let duration=.11+.085*random(seed+33.);
    let velocity=(hit-origin)/duration+f.up.xyz*(duration*1.05);
    d=Drop(vec4f(origin,1.4+3.8*b),vec4f(velocity,0.));
 }
 if(d.p.w<=0.){return;}
 var v=d.v.xyz;
 let old=d.p.xyz;
 var stuck=d.v.w;
 let lens=project(old);
 let q=lens.xy/lens.w*vec2f(1,-1)*f.size.zw+center;
 let jet=(q-f.aim.xy)/130.;
 let fan=f.pull.w*exp(-sq(jet));
 let wind=(jet.x*f.right.xyz-jet.y*f.up.xyz)*fan;
 if(stuck==0.){v+=dt*(wind*4.-vec3f(0,2.1,0));}
 else{v=mix(v,vec3f(0,-.016-.078*a*a*a,0)+wind*.29,1.-exp(-dt*11.));}
 var p=old+dt*v;
 let clip=project(p);
 let uv=vec2i((clip.xy/clip.w*vec2f(1,-1)+1.)*f.size.zw/f.size.xy);
 let z=surfaceDepth(uv);
 let offset=z-dot(p-vec3f(-.004,-.018,.03),f.back.xyz);
 if(z>-.25 && (offset>0.||stuck>0.) && abs(offset)<.13){
    if(stuck==0. && a>.82 && dot(v,f.back.xyz)<-.4){
        v=f.back.xyz*(.25+b*.62)+f.right.xyz*(random(seed+13.)-.5)*1.4+f.up.xyz*(a-.4);
    }else{
        if(stuck==0.){v=vec3f(0,-.025,0);}
        stuck=1.;
        let slope=surfaceDepth(uv+vec2i(2,0))-surfaceDepth(uv-vec2i(2,0));
        v-=f.right.xyz*clamp(slope*3.,-.015,.015);
    }
    p+=f.back.xyz*(offset+.00068);
 }else{stuck=0.;}
 water[i]=Drop(vec4f(p,d.p.w-dt*(1.+9.*fan)),vec4f(v,stuck));
}
@vertex fn spray(@builtin(vertex_index) i:u32,@builtin(instance_index) id:u32)->Quad{
 let d=drops[id];let c=corner(i);
 if(d.p.w<=0.){return Quad(vec4f(2,2,2,1),c,0u);}
 let seed=random(vec2f(f32(id),13.));
 let size=(.38+1.55*seed*seed)*min(1.,d.p.w*3.)*f.back.w;
 let pos=project(d.p.xyz);
 let extent=vec2f(size,size*(1.+.33*d.v.w));
 return Quad(vec4f(pos.xy+c*extent/f.size.zw,pos.z-.0009,pos.w),c,id);
}
@fragment fn glass(a:Quad)->@location(0) vec4f{
 let r=dot(a.uv,a.uv);
 let rim=smoothstep(.54,1.,r);
 let glint=exp(-sq((a.uv-vec2f(-.33,.42))*4.3));
 let caustic=exp(-sq((a.uv-vec2f(.22,-.58))*2.4));
 let col=vec3f(.11,.135,.155)+vec3f(.9,.96,1.)*(glint+.48*caustic+.23*rim);
 let alpha=(1.-smoothstep(.72,1.,r))*(.17+.74*glint+.44*caustic+.36*rim);
 return vec4f(col,alpha);
}
