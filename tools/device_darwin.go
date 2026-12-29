//go:build cgo

package main

import (
	"fmt"
	"unsafe"
 "github.com/sunqirui1987/spx-nobody/internal/anatomy"
 "github.com/sunqirui1987/spx-nobody/src/su"

	"github.com/cogentcore/webgpu/wgpu"
	"github.com/sunqirui1987/spx-nobody/src/cizici"
)

type metalStage struct {
	pipeline *wgpu.RenderPipeline
	group    *wgpu.BindGroup
}

func (s metalStage) bind(pass *wgpu.RenderPassEncoder) {
	pass.SetPipeline(s.pipeline)
	pass.SetBindGroup(0, s.group, nil)
}

type metalRenderer struct {
	device  *wgpu.Device
	adapter *wgpu.Adapter
	surface *wgpu.Surface
	config  wgpu.SurfaceConfiguration
	queue   *wgpu.Queue
	cleanup []func()

	cizici.Dynamics
 buffers [63]*wgpu.Buffer
 views [63]*wgpu.TextureView
 sampler *wgpu.Sampler
 screen []func()
 indices,mouth *wgpu.Buffer
 vertexCount,indexCount,hairCount,mouthCount uint32
 slices [2]*wgpu.TextureView
 cached [2]int
 counts [8]uint32
 render map[string]metalStage
 kernels map[string]metalKernel
 solve [2][7]metalKernel
 offscreen *wgpu.Texture

}

func setupMetal(layer unsafe.Pointer, geometry cizici.Geometry) (*metalRenderer, error) {
	r := &metalRenderer{}
	if err := r.init(layer, geometry); err != nil {
		r.close()
		return nil, err
	}
	return r, nil
}

func (r *metalRenderer) init(layer unsafe.Pointer, geometry cizici.Geometry) (err error) {
	instance := wgpu.CreateInstance(nil)
	r.cleanup = append(r.cleanup, instance.Release)
	if layer==nil{
 r.adapter,err=instance.RequestAdapter(&wgpu.RequestAdapterOptions{PowerPreference:wgpu.PowerPreferenceHighPerformance});if err!=nil{return err}
 r.cleanup=append(r.cleanup,r.adapter.Release)
 r.config.Format=wgpu.TextureFormatBGRA8Unorm
 }else{
 r.surface = instance.CreateSurface(&wgpu.SurfaceDescriptor{MetalLayer: &wgpu.SurfaceDescriptorFromMetalLayer{Layer: layer}})
	r.cleanup = append(r.cleanup, r.surface.Release)
	r.adapter, err = instance.RequestAdapter(&wgpu.RequestAdapterOptions{
		CompatibleSurface: r.surface, PowerPreference: wgpu.PowerPreferenceHighPerformance,
	})
	if err != nil {
		return err
	}
	r.cleanup = append(r.cleanup, r.adapter.Release)
	caps := r.surface.GetCapabilities(r.adapter)
	if len(caps.Formats) == 0 || len(caps.AlphaModes) == 0 {
		return fmt.Errorf("Metal surface has no supported color format")
	}
	r.config = wgpu.SurfaceConfiguration{
		Format: caps.Formats[0], AlphaMode: caps.AlphaModes[0],
		Usage: wgpu.TextureUsageRenderAttachment, PresentMode: wgpu.PresentModeFifo,
	}
	for _, format := range caps.Formats {
		if format == wgpu.TextureFormatBGRA8Unorm {
			r.config.Format = format
			break
		}
	}
	 }
 r.device, err = r.adapter.RequestDevice(nil)
	if err != nil {
		return err
	}
	r.cleanup = append(r.cleanup, r.device.Release)
	r.queue = r.device.GetQueue()
	r.cleanup = append(r.cleanup, r.queue.Release)
	shader, err := r.device.CreateShaderModule(&wgpu.ShaderModuleDescriptor{
		WGSLDescriptor: &wgpu.ShaderModuleWGSLDescriptor{Code: programs},
	})
	if err != nil {
		return err
	}
	defer shader.Release()

	return r.upload(geometry,shader)
}

func releaseAll(list []func()){for i:=len(list)-1;i>=0;i--{list[i]()}}
func (r *metalRenderer) close(){releaseAll(r.screen);releaseAll(r.cleanup)}
func (r *metalRenderer) buffer(size uint64, usage wgpu.BufferUsage, data []byte) (*wgpu.Buffer, error) {
	buffer, err := r.device.CreateBuffer(&wgpu.BufferDescriptor{Size: size, Usage: usage, MappedAtCreation: len(data) != 0})
	if err != nil {
		return nil, err
	}
	r.cleanup = append(r.cleanup, buffer.Release)
	if len(data) != 0 {
		copy(buffer.GetMappedRange(0, uint(len(data))), data)
		if err := buffer.Unmap(); err != nil {
			return nil, err
		}
	}
	return buffer, nil
}

func (r *metalRenderer) bindGroup(layout *wgpu.BindGroupLayout, bindings ...uint32) (*wgpu.BindGroup, error) {
	defer layout.Release()
	entries := make([]wgpu.BindGroupEntry, 0, len(bindings))
	for _, binding := range bindings {
		entry := wgpu.BindGroupEntry{Binding: binding}
		switch binding {
 case 5,6,19,29,33,34,35,60: entry.TextureView=r.views[binding]
 case 20:entry.Sampler=r.sampler
 default:
			entry.Buffer = r.buffers[binding]
			entry.Size = entry.Buffer.GetSize()
		}
		entries = append(entries, entry)
	}
	return r.device.CreateBindGroup(&wgpu.BindGroupDescriptor{Layout: layout, Entries: entries})
}

func (r *metalRenderer) renderPipeline(shader *wgpu.ShaderModule, vertex, fragment string, topology wgpu.PrimitiveTopology, transparent bool, format wgpu.TextureFormat,depth,add bool) (*wgpu.RenderPipeline, error) {
	descriptor := wgpu.RenderPipelineDescriptor{
		Vertex:      wgpu.VertexState{Module: shader, EntryPoint: vertex},
		Primitive:   wgpu.PrimitiveState{Topology: topology, FrontFace: wgpu.FrontFaceCCW, CullMode: wgpu.CullModeNone},
		Multisample: wgpu.MultisampleState{Count: 1, Mask: 0xffffffff},
		DepthStencil: &wgpu.DepthStencilState{
			Format: wgpu.TextureFormatDepth24Plus, DepthCompare: wgpu.CompareFunctionLess, DepthWriteEnabled: !transparent,
			StencilFront: wgpu.StencilFaceState{Compare: wgpu.CompareFunctionAlways},
			StencilBack:  wgpu.StencilFaceState{Compare: wgpu.CompareFunctionAlways},
		},
	}
	if !depth{descriptor.DepthStencil=nil}
 if fragment != "" {
		target := wgpu.ColorTargetState{Format: format, WriteMask: wgpu.ColorWriteMaskAll}
		if transparent {
			target.Blend = &wgpu.BlendState{
				Color: wgpu.BlendComponent{Operation: wgpu.BlendOperationAdd, SrcFactor: wgpu.BlendFactorSrcAlpha, DstFactor: wgpu.BlendFactorOneMinusSrcAlpha},
				Alpha: wgpu.BlendComponent{Operation: wgpu.BlendOperationAdd, SrcFactor: wgpu.BlendFactorOne, DstFactor: wgpu.BlendFactorOneMinusSrcAlpha},
			}
		}
		if add{one:=wgpu.BlendComponent{Operation:wgpu.BlendOperationAdd,SrcFactor:wgpu.BlendFactorOne,DstFactor:wgpu.BlendFactorOne};target.Blend=&wgpu.BlendState{Color:one,Alpha:one}}
 descriptor.Fragment=&wgpu.FragmentState{Module:shader,EntryPoint:fragment}
 if format!=wgpu.TextureFormatUndefined{descriptor.Fragment.Targets=[]wgpu.ColorTargetState{target}}
	}
	pipeline, err := r.device.CreateRenderPipeline(&descriptor)
	if err != nil {
		return nil, err
	}
	r.cleanup = append(r.cleanup, pipeline.Release)
	return pipeline, nil
}

type metalKernel struct{
 pipeline *wgpu.ComputePipeline
 group *wgpu.BindGroup
}
func (k metalKernel) dispatch(p *wgpu.ComputePassEncoder,n uint32){
 p.SetPipeline(k.pipeline);p.SetBindGroup(0,k.group,nil);p.DispatchWorkgroups((n+63)/64,1,1)
}
func (r *metalRenderer) target(w,h,layers uint32,format wgpu.TextureFormat,list *[]func())(*wgpu.Texture,*wgpu.TextureView,error){
 t,err:=r.device.CreateTexture(&wgpu.TextureDescriptor{Size:wgpu.Extent3D{Width:w,Height:h,DepthOrArrayLayers:layers},Format:format,Dimension:wgpu.TextureDimension2D,MipLevelCount:1,SampleCount:1,Usage:wgpu.TextureUsageRenderAttachment|wgpu.TextureUsageTextureBinding|wgpu.TextureUsageCopySrc})
 if err!=nil{return nil,nil,err};*list=append(*list,t.Release)
 v,err:=t.CreateView(nil);if err!=nil{return nil,nil,err};*list=append(*list,v.Release);return t,v,nil
}
func (r *metalRenderer) upload(g cizici.Geometry,shader *wgpu.ShaderModule)error{
 const storage=wgpu.BufferUsageStorage
 const dst=wgpu.BufferUsageCopyDst
 data:=anatomy.Sections()
 r.vertexCount=uint32(len(g.Rest)/40);r.indexCount=uint32(len(g.Index))
 r.mouthCount=uint32(len(data["mouthIndex"])/4);r.hairCount=uint32(len(data["strands"])/48)
 var err error
 alloc:=func(n int,usage wgpu.BufferUsage,b []byte)*wgpu.Buffer{
  if err!=nil{return nil};if b!=nil{n=len(b)}
  var value *wgpu.Buffer;value,err=r.buffer(uint64(n),usage,b);return value
 }
 r.indices=alloc(0,wgpu.BufferUsageIndex,wgpu.ToBytes(g.Index))
 r.mouth=alloc(0,wgpu.BufferUsageIndex,data["mouthIndex"])
 b:=&r.buffers
 b[0]=alloc(320,wgpu.BufferUsageUniform|dst,nil)
 b[1]=alloc(0,storage,wgpu.ToBytes(g.Rest))
 b[2]=alloc(64*int(r.vertexCount),storage,nil);b[3]=b[2]
 for id,name:=range cizici.Buffers{b[id]=alloc(0,storage,data[name])}
 b[7]=alloc(64*su.Count,storage|dst,nil);b[8]=b[7]
 b[14]=alloc(64*15535,storage|dst,nil);b[16]=alloc(192,wgpu.BufferUsageUniform|dst,nil)
 b[26]=alloc(262144*4,storage|dst,nil);b[27]=alloc(272*su.Count,storage,nil)
 b[28]=alloc(0,storage,wgpu.ToBytes(su.Glass()))
 b[30]=alloc(512*512*4,storage|dst,nil);b[31]=b[30]
 b[32]=alloc(512*512*4,storage|dst|wgpu.BufferUsageCopySrc,nil)
 b[61]=alloc(32*cizici.RainCount,storage,nil);b[62]=b[61]
 if err!=nil{return err}
 copy(wgpu.ToBytes(r.counts[:]),data["counts"])
 for i,size:=range map[int]uint32{6:1024,60:512}{
 _,r.views[i],err=r.target(size,size,1,wgpu.TextureFormatDepth24Plus,&r.cleanup);if err!=nil{return err}
 }
 atlas,view,err:=r.target(4096,4096,2,wgpu.TextureFormatRGBA16Float,&r.cleanup);if err!=nil{return err};r.views[19]=view
 for i:=range r.slices{
 v,err:=atlas.CreateView(&wgpu.TextureViewDescriptor{Dimension:wgpu.TextureViewDimension2D,Format:wgpu.TextureFormatRGBA16Float,Aspect:wgpu.TextureAspectAll,MipLevelCount:1,ArrayLayerCount:1,BaseArrayLayer:uint32(i)})
 if err!=nil{return err};r.slices[i]=v;r.cleanup=append(r.cleanup,v.Release)
 }
 r.sampler,err=r.device.CreateSampler(&wgpu.SamplerDescriptor{AddressModeU:wgpu.AddressModeClampToEdge,AddressModeV:wgpu.AddressModeClampToEdge,AddressModeW:wgpu.AddressModeClampToEdge,MagFilter:wgpu.FilterModeLinear,MinFilter:wgpu.FilterModeLinear,MipmapFilter:wgpu.MipmapFilterModeNearest,MaxAnisotropy:1,LodMaxClamp:32})
 if err!=nil{return err};r.cleanup=append(r.cleanup,r.sampler.Release)
 r.kernels=make(map[string]metalKernel)
 for name,ids:=range map[string][]uint32{
 "predictTissue":{0,10,12,14,16},"finishTissue":{10,14},"relax":nil,"deform":{0,1,2,14,15,42,43},"comb":nil,"stepRain":{0,60,61},
 "pour":{0,7,28},"hashWater":{0,7,26,27},"gatherWater":{7,26,27},"pressure":{7,27},"correctWater":{7,27},"updateWater":{7},"contactWater":nil,"runoff":{0,31,32},
 }{
 pipe,err:=r.device.CreateComputePipeline(&wgpu.ComputePipelineDescriptor{Compute:wgpu.ProgrammableStageDescriptor{Module:shader,EntryPoint:name}})
 if err!=nil{return fmt.Errorf("%s: %w",name,err)};r.cleanup=append(r.cleanup,pipe.Release)
 k:=metalKernel{pipeline:pipe}
 if len(ids)>0{k.group,err=r.bindGroup(pipe.GetBindGroupLayout(0),ids...);if err!=nil{return fmt.Errorf("%s: %w",name,err)};r.cleanup=append(r.cleanup,k.group.Release)}
 r.kernels[name]=k
 }
 solver:=r.kernels["relax"].pipeline
 for variant:=range r.solve{
 for i:=range r.solve[variant]{
 lo,hi:=uint32(cizici.Partitions[i]),uint32(cizici.Partitions[i+1])
 active:=hi;if variant==1{active=lo+uint32(cizici.SensitiveCount[i])}
 b[17]=alloc(0,wgpu.BufferUsageUniform,wgpu.ToBytes([]uint32{lo,active,hi,0}));if err!=nil{return err}
 group,err:=r.bindGroup(solver.GetBindGroupLayout(0),9,10,11,12,13,14,16,17)
 if err!=nil{return err};r.cleanup=append(r.cleanup,group.Release)
 r.solve[variant][i]=metalKernel{solver,group}
 }}
 r.render=make(map[string]metalStage)
 rgba,none,color:=wgpu.TextureFormatRGBA16Float,wgpu.TextureFormatUndefined,r.config.Format
 for _,d:=range []struct{name,vs,fs string;target wgpu.TextureFormat;tri,depth,alpha,add bool;ids []uint32}{
 {"contact","contactVertex","contactPixel",wgpu.TextureFormatRG16Float,true,true,false,false,[]uint32{0,3}},
 {"sun","sunDepth","",none,true,true,false,false,[]uint32{0,3}},
 {"rainDepth","rainDepth","",none,true,true,false,false,[]uint32{3}},
 {"sky","background","backdrop",color,false,true,false,false,[]uint32{0}},
 {"mesh","skinVertex","skinPixel",color,true,true,false,false,nil},
 {"mouth","oralVertex","oralPixel",color,true,true,false,false,[]uint32{0,22,23}},
 {"eye","eyes","eyePixel",color,false,true,false,false,[]uint32{0}},
 {"hair","background","compositeHair",color,false,true,true,false,nil},
 {"snow","particle","fleck",color,false,true,true,false,[]uint32{0}},
 {"rain","rainVertex","rainPixel",color,false,true,true,false,[]uint32{0,62}},
 {"relief","splat","relief",rgba,false,false,false,true,[]uint32{18}},
 {"pigment","splat","pigment",rgba,false,false,false,true,[]uint32{18}},
 {"waterZ","waterVertex","waterDepth",none,false,true,false,false,nil},
 {"column","waterVertex","waterColumn",wgpu.TextureFormatR16Float,false,false,false,true,nil},
 {"refraction","background","refractWater",color,false,false,false,false,nil},
 }{
 top:=wgpu.PrimitiveTopologyTriangleStrip;if d.tri{top=wgpu.PrimitiveTopologyTriangleList}
 pipe,err:=r.renderPipeline(shader,d.vs,d.fs,top,d.alpha,d.target,d.depth,d.add)
 if err!=nil{return fmt.Errorf("%s: %w",d.name,err)}
 r.cleanup=append(r.cleanup,pipe.Release)
 s:=metalStage{pipeline:pipe}
 if d.ids!=nil{s.group,err=r.bindGroup(pipe.GetBindGroupLayout(0),d.ids...);if err!=nil{return fmt.Errorf("%s: %w",d.name,err)};r.cleanup=append(r.cleanup,s.group.Release)}
 r.render[d.name]=s
 }
 return nil
}
