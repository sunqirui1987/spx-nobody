// Metres, seconds, pascals. The material and shape gradients are in the
// adult rest frame. Store displacements so the undriven state is exactly zero.
struct Cell {
 ids:vec4u, a:vec4f, b:vec4f, c:vec4f, fibre:array<vec4f,3>, channels:vec4f
}
struct Node { pos:vec4f, axis:vec4f, stiffness:vec4f, ranges:vec4f }
struct Joint { ids:vec4u, coeff:vec4f }
struct Motion { u:vec4f, prev:vec4f, vel:vec4f, rhs:vec4f }
@group(0) @binding(9) var<storage,read> cells:array<Cell>;
@group(0) @binding(10) var<storage,read> nodes:array<Node>;
@group(0) @binding(11) var<storage,read> incidence:array<u32>;
@group(0) @binding(12) var<storage,read> links:array<vec4f>;
@group(0) @binding(13) var<storage,read> joints:array<Joint>;
@group(0) @binding(14) var<storage,read_write> state:array<Motion>;
@group(0) @binding(15) var<storage,read> stencil:array<u32>;
@group(0) @binding(16) var<uniform> activation:array<vec4f,12>;
@group(0) @binding(17) var<uniform> block:vec4u;
const I=mat3x3f(1,0,0,0,1,0,0,0,1);
fn outer(a:vec3f,b:vec3f)->mat3x3f{return mat3x3f(a*b.x,a*b.y,a*b.z);}
fn contract(id:u32)->f32{return activation[id/4u][id%4u];}
fn jawRotate(v:vec3f)->vec3f{
 let t=f.eyeR.w;
 return vec3f(v.x,cos(t)*v.y-sin(t)*v.z,sin(t)*v.y+cos(t)*v.z);
}
fn hinge(p:vec3f)->vec3f{
 let pivot=vec3f(0,-.003,.012);
 return pivot+jawRotate(p-pivot)+vec3f(0,-.0142,.01884)*f.eyeR.w;
}
fn grip(pos:vec3f,anchor:vec3f,shift:vec3f)->vec4f{
 let r=pos-anchor;
 let fall=max(0.,1.-dot(r,r)/.000625);
 let k=fall*fall*48.*smoothstep(0.,.001,length(shift));
 return vec4f(k*shift,k);
}
@compute @workgroup_size(64) fn predictTissue(@builtin(global_invocation_id) id:vec3u){
 let i=id.x;if(i>=arrayLength(&nodes)){return;}
 let node=nodes[i];let p=node.pos.xyz;
 let m=node.pos.w*230400.;
 let u=state[i].u;
 state[i].prev=u;
 var rhs=vec4f((u.xyz+state[i].vel.xyz/480.)*m,m);
 let j=(hinge(p)-p)*node.axis.w;
 let axis=node.axis.xyz;
 rhs+=vec4f(j*node.stiffness.y+axis*dot(axis,j)*(node.stiffness.x-node.stiffness.y),node.stiffness.y);
 let side=select(0u,1u,p.x<0.);
 for(var k=u32(node.ranges.z);k<u32(node.ranges.w);k+=2u){
  let fibre=links[k];
  let force=fibre.w*contract(2u*u32(links[k+1u].x)+side);
  rhs+=vec4f((j+fibre.xyz)*force,force);
 }
 rhs+=grip(p,f.grab.xyz,f.pull.xyz)+grip(p,f.other.xyz,f.tug.xyz);
 state[i].rhs=rhs;
}
fn jac(a:vec3f,b:vec3f,c:vec3f)->mat3x3f{return mat3x3f(cross(b,c),cross(c,a),cross(a,b));}
struct Partial { force:vec4f, xx:vec4f, yz:vec2f, minStep:f32 }
var<workgroup> partial:array<Partial,64>;
@compute @workgroup_size(64) fn relax(@builtin(global_invocation_id) id:vec3u,@builtin(local_invocation_index) tid:u32){
 let i=block.x+id.x/4u;let lane=tid%4u;
 let safeID=min(i,block.y-1u);let node=nodes[safeID];let u=state[safeID].u.xyz;let rhs=state[safeID].rhs;var minStep=1.;
 var force=vec3f(0);var diag=0.;var H=mat3x3f();
 if(i<block.y){
 if(lane==0u){
 force=rhs.xyz-u*rhs.w;
 diag=rhs.w+.00001;
 H=outer(node.axis.xyz,node.axis.xyz)*(node.stiffness.x-node.stiffness.y);
 force-=H*u;
 for(var k=u32(node.ranges.y);k<u32(node.ranges.z);k++){
   let e=links[k];let j=bitcast<u32>(e.x);
   var other=state[j].prev.xyz;
   if(j<block.x||j>=block.z){other=state[j].u.xyz;}
   let d=(nodes[j].pos.xyz-node.pos.xyz)+(other-u);
   let r=max(length(d),1e-8);let t=d/r;
   force+=e.z*(r-e.y)*t;
   H+=outer(t,t)*e.z;
 }
 }
 for(var k=u32(node.stiffness.w)+lane;k<u32(node.ranges.x);k+=4u){
   let entry=incidence[k];let slot=entry&3u;
   if((entry&0x80000000u)!=0u){
    let s=joints[(entry&0x7fffffffu)>>2u];
    let b=vec4f(1.,-s.coeff.yzw);
    let d=state[s.ids.x].u.xyz+b.y*state[s.ids.y].u.xyz+b.z*state[s.ids.z].u.xyz+b.w*state[s.ids.w].u.xyz;
    force-=s.coeff.x*b[slot]*d;
    diag+=s.coeff.x*b[slot]*b[slot];continue;
   }
   let cell=cells[entry>>2u];let ix=cell.ids;
   let G=transpose(mat3x3f(cell.a.xyz,cell.b.xyz,cell.c.xyz));
   let grad=select(select(-cell.a.xyz-cell.b.xyz-cell.c.xyz,cell.a.xyz,slot==1u),select(cell.b.xyz,cell.c.xyz,slot==3u),slot>=2u);
   let y=state[ix.x].u.xyz;
   let F=I+mat3x3f(state[ix.y].u.xyz-y,state[ix.z].u.xyz-y,state[ix.w].u.xyz-y)*G;
   let co=jac(F[0],F[1],F[2]);let dJ=co*grad;
   let J=dot(co[0],F[0]);
   // The Jacobian varies linearly with a single moving corner.
   minStep=min(minStep,max(0.,J-.08)/max(1e-8,length(dJ)));
   let mu=cell.a.w;let lambda=cell.b.w;
   // Stable neo-Hookean stress and its symmetric 3x3 vertex block.
   force-=mu*(F*grad)+(lambda*(J-1.)-mu)*dJ;
   H+=outer(dJ,dJ)*lambda;
   let old=state[ix.x].prev.xyz;
   let prev=I+mat3x3f(state[ix.y].prev.xyz-old,state[ix.z].prev.xyz-old,state[ix.w].prev.xyz-old)*G;
   let eta=480.*cell.c.w;
   force-=eta*((F-prev)*grad);
   diag+=(mu+eta)*dot(grad,grad);
   for(var q=0u;q<3u;q++){
     let c=u32(cell.channels[q]);if(c==0u){break;}
     let a=cells[entry>>2u].fibre[q];let dir=F*a.xyz;let len=max(.00001,length(dir));let unit=dir/len;
     let w=dot(grad,a.xyz);let goal=1.-.38*contract(c-1u);
     if(len>goal){
       force-=unit*(a.w*w*(len-goal));H+=outer(unit,unit)*(a.w*w*w);
     }
   }
 }
 }
 partial[tid]=Partial(vec4f(force,diag),vec4f(H[0],H[1].y),vec2f(H[1].z,H[2].z),minStep);
 workgroupBarrier();
 if(lane!=0u||i>=block.y){return;}
 for(var j=1u;j<4u;j++){
  let r=partial[tid+j];let a=r.xx;let b=r.yz;minStep=min(minStep,r.minStep);
  force+=r.force.xyz;diag+=r.force.w;
  H+=mat3x3f(a.xyz,vec3f(a.y,a.w,b.x),vec3f(a.z,b));
 }
 H+=I*diag;
 let inv=jac(H[0],H[1],H[2]);
 let d=inv*force/max(1e-18,dot(H[0],inv[0]));
 var limited=d*min(1.,node.stiffness.z/max(1e-10,length(d)));
 if(length(limited)>minStep){
   var scale=1.;
   for(var k=u32(node.stiffness.w);k<u32(node.ranges.x);k++){
    let entry=incidence[k];if((entry&0x80000000u)!=0u){continue;}
    let cell=cells[entry>>2u];let s=entry&3u;let ix=cell.ids;
    let grad=select(select(-cell.a.xyz-cell.b.xyz-cell.c.xyz,cell.a.xyz,s==1u),select(cell.b.xyz,cell.c.xyz,s==3u),s>=2u);
    let y=state[ix.x].u.xyz;
    let F=I+mat3x3f(state[ix.y].u.xyz-y,state[ix.z].u.xyz-y,state[ix.w].u.xyz-y)*transpose(mat3x3f(cell.a.xyz,cell.b.xyz,cell.c.xyz));
    let co=jac(F[0],F[1],F[2]);let slope=dot(co*grad,limited);
    if(slope<0.){scale=min(scale,max(0.,dot(co[0],F[0])-.08)/(-slope));}
   }
   limited*=scale;
 }
 state[i].u=vec4f(u+limited,state[i].u.w);
}
@compute @workgroup_size(64) fn finishTissue(@builtin(global_invocation_id) id:vec3u){
 let i=id.x;if(i>=arrayLength(&state)){return;}
 let v=(state[i].u.xyz-state[i].prev.xyz)*480.;
 state[i].vel=vec4f(v*min(1.,3./max(.0001,length(v))),0.);
 let compression=max(0.,-dot(state[i].u.xyz,nodes[i].axis.xyz));
 let perfusion=mix(state[i].prev.w,compression,select(.006,.078,compression>state[i].prev.w));
 state[i].u.w=perfusion;
}
@group(0) @binding(42) var<storage,read> lipDye:array<vec4f>;
@group(0) @binding(43) var<storage,read> lipEdges:array<u32>;
fn lipSample(k:u32)->vec3f{
 return f.ages.x*lipDye[k].rgb+f.ages.y*lipDye[550u+k].rgb+f.ages.w*lipDye[1650u+k].rgb;
}
fn lipstick(a:Rest)->vec3f{
 let q=a.p[3].w;let lower=q>=256.;let t=(q%256.)/64.-1.;
 let x=12.+12.*sign(t)*(1.-pow(max(0.,1.-abs(t)),.7));
 let y=10.*pow(saturate(a.n[1].w/select(7.8,11.,lower)),.6);
 let i=min(23u,u32(x))+25u*min(9u,u32(y))+select(0u,275u,lower);
 let tx=x-f32(min(23u,u32(x)));let ty=y-f32(min(9u,u32(y)));
 let logDye=mix(mix(lipSample(i),lipSample(i+1u),tx),mix(lipSample(i+25u),lipSample(i+26u),tx),ty);
 return exp(clamp(logDye,vec3f(-1.5),vec3f(1.))*smoothstep(-2.,0.,a.n[1].w));
}
@compute @workgroup_size(64) fn deform(@builtin(global_invocation_id) id:vec3u){
 let i=id.x;if(i>=arrayLength(&rest)){return;}
 let a=rest[i];var p=blend(a.p);let n=normalize(blend(a.n));
 let time=f.key.w;let breath=sin(time*(1.66+f.air.y))*.0014;
 var shift=vec4f(0);var color=a.base;
 if(a.base.w>=0.){
   let side=abs(p.x);
   let cheek=smoothstep(.039,.068,side)*(1.-smoothstep(.008,.052,abs(p.y)));
   let jaw=smoothstep(.017,.054,side)*(1.-smoothstep(.014,.053,abs(p.y+.055)));
   let nose=(1.-smoothstep(.003,.019,side))*(1.-smoothstep(.006,.032,abs(p.y+.005)))*smoothstep(.079,.099,p.z);
   p.x+=sign(p.x)*.001*dot(vec2f(cheek,jaw),f.design.xy);
   p.z+=.001*nose*f.design.z;
   color=vec4f(color.rgb*exp(vec3f(.52,.72,.82)*f.design.w),color.w);
   for(var k=stencil[256u+2u*i];k<stencil[257u+2u*i];k++){
    let v=stencil[k];shift+=state[v&65535u].u*bitcast<f32>(stencil[v>>16u]);
   }
   let e=p-eye(p);
   let lid=(1.-smoothstep(.010,.018,abs(e.x)))*(1.-smoothstep(.004,.013,abs(e.y)))*smoothstep(.004,.009,e.z);
   let shut=f.rim.w*lid;
   // Soften the sharp canthi without moving the eyeball or shifting the lashes off the lid.
   p.y+=f.finish.x*lid*(1.-f.rim.w)*(.00036-.00115*clamp(sign(p.x)*e.x/.011,-1.,1.));
   let smile=f.finish.z;
   let lowerLid=1.-smoothstep(-.003,.003,e.y);
   p.y+=lid*(1.-f.rim.w)*(.00052*f.finish.x*(1.-lowerLid)+.001*smile*smile*f.expression.w*(lowerLid-.28));
   if(f.chart.y>0.){
     let upper=1.-lowerLid;
     let arch=1.-smoothstep(.002,.012,abs(e.x));
     p.y+=.0011*lid*(1.-f.rim.w)*upper*arch;
   }
   let cheekLift=exp(-sq(vec2f(side-.042,p.y+.011)*vec2f(39.,41.)))*smoothstep(.050,.076,p.z)*smile;
   p.y+=cheekLift*.0038;p.z+=cheekLift*.0023;
   p.y+=f.style.w*lid*clamp((abs(p.x)-.032)/.012,-1.,1.);
   p.y-=shut*(.0018+clamp(e.y*.77,-.005,.005));p.z+=shut*.0017;
   let lower=step(255.,a.p[3].w);
   let follow=a.n[0].w;
   let anchor=lower*(hinge(a.p[2].xyz)-a.p[2].xyz);
   if(a.n[2].w>0.){
     let j=min(128u,u32(round(a.p[3].w%256.)));
     let top=blend(rest[lipEdges[j]].p);let base=blend(rest[lipEdges[j+129u]].p);
     let overlap=max(0.,base.y-top.y);
     p.y+=follow*(.5-lower)*overlap;
     let grin=follow*(1.-smoothstep(.010,.026,abs(p.x)))*f.finish.z;
     let opening=select(.48-lower,.39-.59*lower,f.chart.y>0.);
     p.y+=grin*.00084*f.expression.z*opening;
     p.y+=follow*smile*.001*exp(-sq(vec2f(p.x*138.,0.)));
     color=vec4f(color.rgb*lipstick(a),color.w);
   }
   let mouth=mix(shift.xyz,anchor,.62*follow);
   p+=mouth*(1.-.1*f.ages.x);
   let cornerLift=exp(-sq(vec2f(abs(p.x)-.026,p.y+.054)*64.))*smoothstep(.065,.085,p.z)*f.finish.z;
   if(f.chart.y>0.){
     // Compress the lower lip as it is drawn towards the lifted corners.
     let vermilion=smoothstep(.079,.096,p.z)*(1.-smoothstep(.020,.034,abs(p.x)));
     p.y+=.0027*smile*vermilion*exp(-sq(vec2f((p.y+.060)*102.,0.)));
   }
   p.y+=.001*f.expression.y*cornerLift;p.x+=.001*f.expression.x*sign(p.x)*cornerLift;
 }else{
   p.z+=.0015*f.pull.w*sin(p.x*125.+time*22.);
 }
 let h=smoothstep(-.16,-.06,p.y);
 p.y+=breath*(1.-.84*h);p.z+=breath*(1.-h);
 moved[i]=Point(vec4f(p,shift.w),vec4f(n,a.p[0].w),color,vec4f(a.mask.xyz,a.p[1].w));
}
