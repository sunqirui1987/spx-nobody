
// Encoded by src/stage/panel.xgo. One screen-space quad per stroke.
struct Stroke { ends:vec4f, color:vec4f, style:vec4f }
@group(0) @binding(50) var<storage,read> strokes:array<Stroke>;
@group(0) @binding(51) var<storage,read> glyphs:array<u32>;
fn coverage(index:u32, coord:vec2i)->f32{
 if(any(coord<vec2i(0))||any(coord>=vec2i(48))){return 0.;}
 let at=index*2304u+u32(coord.y)*48u+u32(coord.x);
 return f32((glyphs[at>>2u]>>((at&3u)*8u))&255u)/255.;
}
struct Overlay {
 @builtin(position) position:vec4f,
 @location(0) pixel:vec2f, @location(1) ends:vec4f,
 @location(2) color:vec4f, @location(3) radii:vec2f
}
@vertex fn panelVertex(@builtin(vertex_index) i:u32,@builtin(instance_index) id:u32)->Overlay{
 let a=strokes[id];
 let lo=min(a.ends.xy,a.ends.zw);
 let hi=max(a.ends.xy,a.ends.zw);
 let pixel=(lo+hi)*.5+corner(i)*((hi-lo)*.5+vec2f(max(0.,a.style.x+max(0.,a.style.y)+2.)));
 let ndc=(pixel/a.style.zw*2.-1.)*vec2f(1.,-1.);
 return Overlay(vec4f(ndc,0.,1.),pixel,a.ends,a.color,a.style.xy);
}
@fragment fn panelPixel(a:Overlay)->@location(0) vec4f {
 let dir=a.ends.zw-a.ends.xy;
 let p=a.pixel-a.ends.xy;
 let t=clamp(dot(p,dir)/max(.0001,dot(dir,dir)),0.,1.);
 var d=abs(length(p-t*dir)-a.radii.y)-a.radii.x;
 if(a.radii.y<0.){
   let q=abs(p-.5*dir)-.5*abs(dir);
   d=length(max(q,vec2f(0)))+min(max(q.x,q.y),0.)-a.radii.x;
 }
 let aa=max(.3,.55*fwidth(d));
 if(a.radii.x<0.){
   let idx=u32(round(-a.radii.x-1.));
   let xy=p*48./dir-.5;
   let q=vec2i(floor(xy));let fxy=fract(xy);
   let v=mix(mix(coverage(idx,q),coverage(idx,q+vec2i(1,0)),fxy.x),
             mix(coverage(idx,q+vec2i(0,1)),coverage(idx,q+vec2i(1,1)),fxy.x),fxy.y);
   return vec4f(a.color.rgb,a.color.a*v);
 }
 return vec4f(a.color.rgb,a.color.a*(1.-smoothstep(-aa,aa,d)));
}
