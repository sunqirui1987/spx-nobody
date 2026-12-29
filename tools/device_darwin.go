//go:build cgo

package main

import (
	"fmt"
	"github.com/sunqirui1987/spx-nobody/characters"
	"github.com/sunqirui1987/spx-nobody/src/su"
	"unsafe"

	"github.com/cogentcore/webgpu/wgpu"
	"github.com/sunqirui1987/spx-nobody/src/cizici"
)

type nativeStage struct {
	pipeline *wgpu.RenderPipeline
	group    *wgpu.BindGroup
}

func (s nativeStage) bind(pass *wgpu.RenderPassEncoder) {
	pass.SetPipeline(s.pipeline)
	pass.SetBindGroup(0, s.group, nil)
}

type nativeRenderer struct {
	overlay []float32
	device  *wgpu.Device
	adapter *wgpu.Adapter
	surface *wgpu.Surface
	config  wgpu.SurfaceConfiguration
	queue   *wgpu.Queue
	cleanup []func()

	cizici.Dynamics
	buffers                                        [63]*wgpu.Buffer
	views                                          [63]*wgpu.TextureView
	sampler                                        *wgpu.Sampler
	screen                                         []func()
	indices, mouth                                 *wgpu.Buffer
	vertexCount, indexCount, hairCount, mouthCount uint32
	slices                                         [2]*wgpu.TextureView
	cached                                         [2]int
	counts                                         [8]uint32
	render                                         map[string]nativeStage
	kernels                                        map[string]nativeKernel
	solve                                          [2][7]nativeKernel
	offscreen                                      *wgpu.Texture
}

func setupNative(layer unsafe.Pointer, geometry cizici.Geometry) (*nativeRenderer, error) {
	r := &nativeRenderer{}
	if err := r.init(layer, geometry); err != nil {
		r.close()
		return nil, err
	}
	return r, nil
}

func (r *nativeRenderer) init(layer unsafe.Pointer, geometry cizici.Geometry) (err error) {
	instance := wgpu.CreateInstance(nil)
	r.cleanup = append(r.cleanup, instance.Release)
	if layer == nil {
		r.adapter, err = instance.RequestAdapter(&wgpu.RequestAdapterOptions{PowerPreference: wgpu.PowerPreferenceHighPerformance})
		if err != nil {
			return err
		}
		r.cleanup = append(r.cleanup, r.adapter.Release)
		r.config.Format = wgpu.TextureFormatBGRA8Unorm
	} else {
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
			return fmt.Errorf("GPU surface has no supported color format")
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

	return r.upload(geometry, shader)
}

func releaseAll(list []func()) {
	for i := len(list) - 1; i >= 0; i-- {
		list[i]()
	}
}
func (r *nativeRenderer) close() { releaseAll(r.screen); releaseAll(r.cleanup) }
func (r *nativeRenderer) buffer(size uint64, usage wgpu.BufferUsage, data []byte) (*wgpu.Buffer, error) {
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

func (r *nativeRenderer) bindGroup(layout *wgpu.BindGroupLayout, bindings ...uint32) (*wgpu.BindGroup, error) {
	defer layout.Release()
	entries := make([]wgpu.BindGroupEntry, 0, len(bindings))
	for _, binding := range bindings {
		entry := wgpu.BindGroupEntry{Binding: binding}
		switch binding {
		case 5, 6, 19, 29, 33, 34, 35, 52, 60:
			entry.TextureView = r.views[binding]
		case 20:
			entry.Sampler = r.sampler
		default:
			entry.Buffer = r.buffers[binding]
			entry.Size = entry.Buffer.GetSize()
		}
		entries = append(entries, entry)
	}
	return r.device.CreateBindGroup(&wgpu.BindGroupDescriptor{Layout: layout, Entries: entries})
}

func (r *nativeRenderer) renderPipeline(shader *wgpu.ShaderModule, vertex, fragment string, topology wgpu.PrimitiveTopology, transparent bool, format wgpu.TextureFormat, depth, add bool) (*wgpu.RenderPipeline, error) {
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
	if !depth {
		descriptor.DepthStencil = nil
	} else if fragment == "refractWater" {
		descriptor.DepthStencil.DepthCompare = wgpu.CompareFunctionAlways
		descriptor.DepthStencil.DepthWriteEnabled = false
	}
	if fragment != "" {
		target := wgpu.ColorTargetState{Format: format, WriteMask: wgpu.ColorWriteMaskAll}
		if transparent {
			target.Blend = &wgpu.BlendState{
				Color: wgpu.BlendComponent{Operation: wgpu.BlendOperationAdd, SrcFactor: wgpu.BlendFactorSrcAlpha, DstFactor: wgpu.BlendFactorOneMinusSrcAlpha},
				Alpha: wgpu.BlendComponent{Operation: wgpu.BlendOperationAdd, SrcFactor: wgpu.BlendFactorOne, DstFactor: wgpu.BlendFactorOneMinusSrcAlpha},
			}
		}
		if add {
			one := wgpu.BlendComponent{Operation: wgpu.BlendOperationAdd, SrcFactor: wgpu.BlendFactorOne, DstFactor: wgpu.BlendFactorOne}
			target.Blend = &wgpu.BlendState{Color: one, Alpha: one}
		}
		descriptor.Fragment = &wgpu.FragmentState{Module: shader, EntryPoint: fragment}
		if format != wgpu.TextureFormatUndefined {
			descriptor.Fragment.Targets = []wgpu.ColorTargetState{target}
		}
	}
	pipeline, err := r.device.CreateRenderPipeline(&descriptor)
	if err != nil {
		return nil, err
	}
	return pipeline, nil
}

type nativeKernel struct {
	pipeline *wgpu.ComputePipeline
	group    *wgpu.BindGroup
}

func (k nativeKernel) dispatch(p *wgpu.ComputePassEncoder, n uint32) {
	p.SetPipeline(k.pipeline)
	p.SetBindGroup(0, k.group, nil)
	p.DispatchWorkgroups((n+63)/64, 1, 1)
}
func (r *nativeRenderer) target(w, h, layers uint32, format wgpu.TextureFormat, list *[]func()) (*wgpu.Texture, *wgpu.TextureView, error) {
	t, err := r.device.CreateTexture(&wgpu.TextureDescriptor{Size: wgpu.Extent3D{Width: w, Height: h, DepthOrArrayLayers: layers}, Format: format, Dimension: wgpu.TextureDimension2D, MipLevelCount: 1, SampleCount: 1, Usage: wgpu.TextureUsageRenderAttachment | wgpu.TextureUsageTextureBinding | wgpu.TextureUsageCopySrc})
	if err != nil {
		return nil, nil, err
	}
	*list = append(*list, t.Release)
	v, err := t.CreateView(nil)
	if err != nil {
		return nil, nil, err
	}
	*list = append(*list, v.Release)
	return t, v, nil
}
func (r *nativeRenderer) uploadCharts() error {
	data := characters.SkinAtlas()
	size := wgpu.Extent3D{Width: characters.ChartWidth, Height: characters.ChartHeight, DepthOrArrayLayers: uint32(len(data) / characters.ChartBytes)}
	tex, err := r.device.CreateTexture(&wgpu.TextureDescriptor{Size: size, Format: wgpu.TextureFormatRGBA8Unorm, Dimension: wgpu.TextureDimension2D, MipLevelCount: 1, SampleCount: 1, Usage: wgpu.TextureUsageCopyDst | wgpu.TextureUsageTextureBinding})
	if err != nil {
		return err
	}
	r.cleanup = append(r.cleanup, tex.Release)
	layout := wgpu.TextureDataLayout{BytesPerRow: 4 * size.Width, RowsPerImage: size.Height}
	if err = r.queue.WriteTexture(&wgpu.ImageCopyTexture{Texture: tex, Aspect: wgpu.TextureAspectAll}, data, &layout, &size); err != nil {
		return err
	}
	view, err := tex.CreateView(&wgpu.TextureViewDescriptor{Format: wgpu.TextureFormatRGBA8Unorm, Dimension: wgpu.TextureViewDimension2DArray, Aspect: wgpu.TextureAspectAll, MipLevelCount: 1, ArrayLayerCount: size.DepthOrArrayLayers})
	if err != nil {
		return err
	}
	r.views[52] = view
	r.cleanup = append(r.cleanup, view.Release)
	return nil
}
func (r *nativeRenderer) upload(g cizici.Geometry, shader *wgpu.ShaderModule) error {
	const storage = wgpu.BufferUsageStorage
	const dst = wgpu.BufferUsageCopyDst
	data := characters.Sections()
	r.vertexCount = uint32(len(g.Rest) / 40)
	r.indexCount = uint32(len(g.Index))
	r.mouthCount = uint32(len(data["mouthIndex"]) / 4)
	r.hairCount = uint32(len(data["strands"]) / 48)
	var err error
	alloc := func(n int, usage wgpu.BufferUsage, b []byte) *wgpu.Buffer {
		if err != nil {
			return nil
		}
		if b != nil {
			n = len(b)
		}
		var value *wgpu.Buffer
		value, err = r.buffer(uint64(n), usage, b)
		return value
	}
	r.indices = alloc(0, wgpu.BufferUsageIndex, wgpu.ToBytes(g.Index))
	r.mouth = alloc(0, wgpu.BufferUsageIndex, data["mouthIndex"])
	b := &r.buffers
	b[0] = alloc(4*cizici.FrameSize, wgpu.BufferUsageUniform|dst, nil)
	b[50] = alloc(65536, storage|dst, nil)
	b[51] = alloc(0, storage, data["glyphs"])
	if err := r.uploadCharts(); err != nil {
		return err
	}
	b[1] = alloc(0, storage|dst, wgpu.ToBytes(g.Rest))
	b[2] = alloc(64*int(r.vertexCount), storage, nil)
	b[3] = b[2]
	for id, name := range cizici.Buffers {
		b[id] = alloc(0, storage, data[name])
	}
	b[7] = alloc(64*su.Count, storage|dst, nil)
	b[8] = b[7]
	b[14] = alloc(64*15535, storage|dst, nil)
	b[16] = alloc(192, wgpu.BufferUsageUniform|dst, nil)
	b[26] = alloc(262144*4, storage|dst, nil)
	b[27] = alloc(272*su.Count, storage, nil)
	b[28] = alloc(0, storage, wgpu.ToBytes(su.Glass()))
	b[30] = alloc(512*512*4, storage|dst, nil)
	b[31] = b[30]
	b[32] = alloc(512*512*4, storage|dst|wgpu.BufferUsageCopySrc, nil)
	b[61] = alloc(32*cizici.RainCount, storage, nil)
	b[62] = b[61]
	if err != nil {
		return err
	}
	copy(wgpu.ToBytes(r.counts[:]), data["counts"])
	for i, size := range map[int]uint32{6: 1024, 60: 512} {
		_, r.views[i], err = r.target(size, size, 1, wgpu.TextureFormatDepth24Plus, &r.cleanup)
		if err != nil {
			return err
		}
	}
	atlas, view, err := r.target(4096, 4096, 2, wgpu.TextureFormatRGBA16Float, &r.cleanup)
	if err != nil {
		return err
	}
	r.views[19] = view
	for i := range r.slices {
		v, err := atlas.CreateView(&wgpu.TextureViewDescriptor{Dimension: wgpu.TextureViewDimension2D, Format: wgpu.TextureFormatRGBA16Float, Aspect: wgpu.TextureAspectAll, MipLevelCount: 1, ArrayLayerCount: 1, BaseArrayLayer: uint32(i)})
		if err != nil {
			return err
		}
		r.slices[i] = v
		r.cleanup = append(r.cleanup, v.Release)
	}
	r.sampler, err = r.device.CreateSampler(&wgpu.SamplerDescriptor{AddressModeU: wgpu.AddressModeClampToEdge, AddressModeV: wgpu.AddressModeClampToEdge, AddressModeW: wgpu.AddressModeClampToEdge, MagFilter: wgpu.FilterModeLinear, MinFilter: wgpu.FilterModeLinear, MipmapFilter: wgpu.MipmapFilterModeNearest, MaxAnisotropy: 1, LodMaxClamp: 32})
	if err != nil {
		return err
	}
	r.cleanup = append(r.cleanup, r.sampler.Release)
	r.kernels = make(map[string]nativeKernel)
	for name, ids := range map[string][]uint32{
		"predictTissue": {0, 10, 12, 14, 16}, "finishTissue": {10, 14}, "relax": nil, "deform": {0, 1, 2, 14, 15, 42, 43}, "comb": nil, "stepRain": {0, 60, 61}, "rainWetContact": nil,
		"pour": {0, 7, 28}, "hashWater": {0, 7, 26, 27}, "gatherWater": {7, 26, 27}, "pressure": {7, 27}, "correctWater": {7, 27}, "updateWater": {7}, "contactWater": nil, "runoff": {0, 31, 32},
	} {
		pipe, err := r.device.CreateComputePipeline(&wgpu.ComputePipelineDescriptor{Compute: wgpu.ProgrammableStageDescriptor{Module: shader, EntryPoint: name}})
		if err != nil {
			return fmt.Errorf("%s: %w", name, err)
		}
		r.cleanup = append(r.cleanup, pipe.Release)
		k := nativeKernel{pipeline: pipe}
		if len(ids) > 0 {
			k.group, err = r.bindGroup(pipe.GetBindGroupLayout(0), ids...)
			if err != nil {
				return fmt.Errorf("%s: %w", name, err)
			}
			r.cleanup = append(r.cleanup, k.group.Release)
		}
		r.kernels[name] = k
	}
	solver := r.kernels["relax"].pipeline
	for variant := range r.solve {
		for i := range r.solve[variant] {
			lo, hi := uint32(cizici.Partitions[i]), uint32(cizici.Partitions[i+1])
			active := hi
			if variant == 1 {
				active = lo + uint32(cizici.SensitiveCount[i])
			}
			b[17] = alloc(0, wgpu.BufferUsageUniform, wgpu.ToBytes([]uint32{lo, active, hi, 0}))
			if err != nil {
				return err
			}
			group, err := r.bindGroup(solver.GetBindGroupLayout(0), 9, 10, 11, 12, 13, 14, 16, 17)
			if err != nil {
				return err
			}
			r.cleanup = append(r.cleanup, group.Release)
			r.solve[variant][i] = nativeKernel{solver, group}
		}
	}
	r.render = make(map[string]nativeStage)
	rgba, none, color := wgpu.TextureFormatRGBA16Float, wgpu.TextureFormatUndefined, r.config.Format
	for _, d := range []struct {
		name, vs, fs           string
		target                 wgpu.TextureFormat
		tri, depth, alpha, add bool
		ids                    []uint32
	}{
		{"contact", "contactVertex", "contactPixel", wgpu.TextureFormatRG16Float, true, true, false, false, []uint32{0, 3}},
		{"sun", "sunDepth", "", none, true, true, false, false, []uint32{0, 3}},
		{"rainDepth", "rainDepth", "", none, true, true, false, false, []uint32{3}},
		{"panel", "panelVertex", "panelPixel", color, false, false, true, false, []uint32{50, 51}},
		{"sky", "background", "backdrop", color, false, true, false, false, []uint32{0}},
		{"mesh", "skinVertex", "skinPixel", color, true, true, false, false, nil},
		{"mouth", "oralVertex", "oralPixel", color, true, true, false, false, []uint32{0, 22, 23}},
		{"eye", "eyes", "eyePixel", color, false, true, false, false, []uint32{0}},
		{"hair", "background", "compositeHair", color, false, true, true, false, nil},
		{"snow", "particle", "fleck", color, false, true, true, false, []uint32{0}},
		{"rain", "rainVertex", "rainPixel", color, false, true, true, false, nil},
		{"relief", "splat", "relief", rgba, false, false, false, true, []uint32{18}},
		{"pigment", "splat", "pigment", rgba, false, false, false, true, []uint32{18}},
		{"waterZ", "waterVertex", "waterDepth", none, false, true, false, false, nil},
		{"column", "waterVertex", "waterColumn", wgpu.TextureFormatR16Float, false, false, false, true, nil},
		{"refraction", "background", "refractWater", color, false, false, false, false, nil},
		{"refractionWithRain", "background", "refractWater", color, false, true, false, false, nil},
	} {
		top := wgpu.PrimitiveTopologyTriangleStrip
		if d.tri {
			top = wgpu.PrimitiveTopologyTriangleList
		}
		pipe, err := r.renderPipeline(shader, d.vs, d.fs, top, d.alpha, d.target, d.depth, d.add)
		if err != nil {
			return fmt.Errorf("%s: %w", d.name, err)
		}
		r.cleanup = append(r.cleanup, pipe.Release)
		s := nativeStage{pipeline: pipe}
		if d.ids != nil {
			s.group, err = r.bindGroup(pipe.GetBindGroupLayout(0), d.ids...)
			if err != nil {
				return fmt.Errorf("%s: %w", d.name, err)
			}
			r.cleanup = append(r.cleanup, s.group.Release)
		}
		r.render[d.name] = s
	}
	return nil
}
func (r *nativeRenderer) resize(w, h uint32) error {
	releaseAll(r.screen)
	r.screen = nil
	r.config.Width, r.config.Height = w, h
	if r.surface != nil {
		r.surface.Configure(r.adapter, r.device, &r.config)
	} else {
		t, v, err := r.target(w, h, 1, r.config.Format, &r.screen)
		if err != nil {
			return err
		}
		r.offscreen = t
		r.views[40] = v
	}
	for i, format := range map[int]wgpu.TextureFormat{5: wgpu.TextureFormatDepth24Plus, 29: wgpu.TextureFormatRG16Float, 33: wgpu.TextureFormatDepth24Plus, 34: r.config.Format, 35: wgpu.TextureFormatR16Float, 39: wgpu.TextureFormatDepth24Plus} {
		_, v, err := r.target(w, h, 1, format, &r.screen)
		if err != nil {
			return err
		}
		r.views[i] = v
	}
	b, err := r.device.CreateBuffer(&wgpu.BufferDescriptor{Size: uint64(w) * uint64(h) * 20, Usage: wgpu.BufferUsageStorage | wgpu.BufferUsageCopyDst})
	if err != nil {
		return err
	}
	r.screen = append(r.screen, b.Release)
	r.buffers[24], r.buffers[25] = b, b
	for name, bindings := range map[string][]uint32{
		"mesh": {0, 1, 3, 5, 6, 19, 20, 21, 31, 52}, "hair": {0, 25}, "waterZ": {0, 5, 8}, "column": {0, 5, 8},
		"refraction": {0, 33, 34, 35}, "refractionWithRain": {0, 33, 34, 35}, "rain": {0, 6, 20, 33, 34, 35, 62},
	} {
		s := r.render[name]
		s.group, err = r.bindGroup(s.pipeline.GetBindGroupLayout(0), bindings...)
		if err != nil {
			return fmt.Errorf("%s: %w", name, err)
		}
		r.render[name] = s
		r.screen = append(r.screen, s.group.Release)
	}
	for name, bindings := range map[string][]uint32{"comb": {0, 3, 4, 5, 24}, "contactWater": {0, 5, 7, 29, 30}, "rainWetContact": {0, 5, 29, 30, 62}} {
		s := r.kernels[name]
		s.group, err = r.bindGroup(s.pipeline.GetBindGroupLayout(0), bindings...)
		if err != nil {
			return fmt.Errorf("%s: %w", name, err)
		}
		r.kernels[name] = s
		r.screen = append(r.screen, s.group.Release)
	}
	return nil
}
func beginNativePass(e *wgpu.CommandEncoder, color, depth *wgpu.TextureView) *wgpu.RenderPassEncoder {
	d := &wgpu.RenderPassDescriptor{}
	if color != nil {
		d.ColorAttachments = []wgpu.RenderPassColorAttachment{{View: color, LoadOp: wgpu.LoadOpClear, StoreOp: wgpu.StoreOpStore}}
	}
	if depth != nil {
		d.DepthStencilAttachment = &wgpu.RenderPassDepthStencilAttachment{View: depth, DepthLoadOp: wgpu.LoadOpClear, DepthClearValue: 1, DepthStoreOp: wgpu.StoreOpStore}
	}
	return e.BeginRenderPass(d)
}
func endNativePass(p *wgpu.RenderPassEncoder) error     { defer p.Release(); return p.End() }
func endNativeCompute(p *wgpu.ComputePassEncoder) error { defer p.Release(); return p.End() }
func (r *nativeRenderer) mesh(p *wgpu.RenderPassEncoder, name string) {
	r.render[name].bind(p)
	b, n := r.indices, r.indexCount
	if name == "mouth" {
		b, n = r.mouth, r.mouthCount
	}
	p.SetIndexBuffer(b, wgpu.IndexFormatUint32, 0, uint64(n)*4)
	p.DrawIndexed(n, 1, 0, 0, 0)
}
func (r *nativeRenderer) quad(p *wgpu.RenderPassEncoder, name string, n uint32) {
	r.render[name].bind(p)
	p.Draw(4, n, 0, 0)
}
func (r *nativeRenderer) atlasPass(e *wgpu.CommandEncoder, v []float32) error {
	var first uint32
	for i, w := range v[24:28] {
		layer := i % 2
		if w > 0 && r.cached[layer] != i+1 {
			p := beginNativePass(e, r.slices[layer], nil)
			r.render["relief"].bind(p)
			p.Draw(4, r.counts[2*i], 0, first)
			r.render["pigment"].bind(p)
			p.Draw(4, r.counts[2*i+1], 0, first+r.counts[2*i])
			if err := endNativePass(p); err != nil {
				return err
			}
			r.cached[layer] = i + 1
		}
		first += r.counts[2*i] + r.counts[2*i+1]
	}
	return nil
}
func (r *nativeRenderer) waterPass(e *wgpu.CommandEncoder, v []float32) error {
	if v[78] > 0 {
		p := e.BeginComputePass(nil)
		r.kernels["pour"].dispatch(p, su.Count)
		if err := endNativeCompute(p); err != nil {
			return err
		}
	}
	n := r.Water(v)
	for i := 0; i < n; i++ {
		if err := e.ClearBuffer(r.buffers[26], 0, 262144*4); err != nil {
			return err
		}
		p := e.BeginComputePass(nil)
		r.kernels["hashWater"].dispatch(p, su.Count)
		r.kernels["gatherWater"].dispatch(p, su.Count)
		for j := 0; j < 3; j++ {
			r.kernels["pressure"].dispatch(p, su.Count)
			r.kernels["correctWater"].dispatch(p, su.Count)
			r.kernels["updateWater"].dispatch(p, su.Count)
		}
		r.kernels["contactWater"].dispatch(p, su.Count)
		if err := endNativeCompute(p); err != nil {
			return err
		}
	}
	return nil
}

func (r *nativeRenderer) filmPass(e *wgpu.CommandEncoder) error {
	if err := e.ClearBuffer(r.buffers[32], 0, 512*512*4); err != nil {
		return err
	}
	p := e.BeginComputePass(nil)
	r.kernels["runoff"].dispatch(p, 512*512)
	if err := endNativeCompute(p); err != nil {
		return err
	}
	return e.CopyBufferToBuffer(r.buffers[32], 0, r.buffers[30], 0, 512*512*4)
}
func (r *nativeRenderer) draw(v []float32, w, h uint32, raining bool) error {
	if w != r.config.Width || h != r.config.Height {
		if err := r.resize(w, h); err != nil {
			return err
		}
	}
	pose := r.Expressions(v)
	rain := r.Rain(v, raining)
	if err := r.queue.WriteBuffer(r.buffers[16], 0, wgpu.ToBytes(pose)); err != nil {
		return err
	}
	if err := r.queue.WriteBuffer(r.buffers[0], 0, wgpu.ToBytes(v)); err != nil {
		return err
	}
	view := r.views[40]
	if r.surface != nil {
		texture, err := r.surface.GetCurrentTexture()
		if err != nil {
			return err
		}
		view, err = texture.CreateView(nil)
		if err != nil {
			return err
		}
		defer view.Release()
	}
	e, err := r.device.CreateCommandEncoder(nil)
	if err != nil {
		return err
	}
	defer e.Release()
	if err = r.atlasPass(e, v); err != nil {
		return err
	}
	if v[15] <= v[76]+.00001 {
		for _, i := range []int{14, 30} {
			if err = e.ClearBuffer(r.buffers[i], 0, r.buffers[i].GetSize()); err != nil {
				return err
			}
		}
	}
	steps, idle := r.Tissue(float64(v[76]))
	p := e.BeginComputePass(nil)
	for j := 0; j < steps; j++ {
		r.kernels["predictTissue"].dispatch(p, 15535)
		for iter := 0; iter < 4; iter++ {
			for i := 0; i < 7; i++ {
				variant, n := 0, cizici.Partitions[i+1]-cizici.Partitions[i]
				if iter >= 2 && idle {
					variant, n = 1, cizici.SensitiveCount[i]
				}
				r.solve[variant][i].dispatch(p, uint32(n*4))
			}
		}
		r.kernels["finishTissue"].dispatch(p, 15535)
	}
	r.kernels["deform"].dispatch(p, r.vertexCount)
	if err = endNativeCompute(p); err != nil {
		return err
	}
	pass := beginNativePass(e, r.views[29], r.views[5])
	r.mesh(pass, "contact")
	if err = endNativePass(pass); err != nil {
		return err
	}
	pass = beginNativePass(e, nil, r.views[6])
	r.mesh(pass, "sun")
	if err = endNativePass(pass); err != nil {
		return err
	}
	if rain {
		pass = beginNativePass(e, nil, r.views[60])
		r.mesh(pass, "rainDepth")
		if err = endNativePass(pass); err != nil {
			return err
		}
	}
	if err = e.ClearBuffer(r.buffers[24], 0, uint64(w)*uint64(h)*20); err != nil {
		return err
	}
	p = e.BeginComputePass(nil)
	if rain {
		r.kernels["stepRain"].dispatch(p, cizici.RainCount)
		r.kernels["rainWetContact"].dispatch(p, cizici.RainCount)
	}
	r.kernels["comb"].dispatch(p, r.hairCount)
	if err = endNativeCompute(p); err != nil {
		return err
	}
	wet := v[79] > 0
	scene := view
	if wet {
		if err = r.waterPass(e, v); err != nil {
			return err
		}
	}
	if wet || rain {
		scene = r.views[34]
	}
	if wet || rain || v[63] < 0 {
		if err = r.filmPass(e); err != nil {
			return err
		}
	}
	pass = beginNativePass(e, scene, r.views[39])
	r.quad(pass, "sky", 1)
	r.mesh(pass, "mesh")
	r.mesh(pass, "mouth")
	r.quad(pass, "eye", 2)
	r.quad(pass, "hair", 1)
	if v[47]+v[67] > 0 {
		r.quad(pass, "snow", 128+uint32(v[47]*980))
	}
	if err = endNativePass(pass); err != nil {
		return err
	}
	if wet {
		pass = beginNativePass(e, nil, r.views[33])
		r.quad(pass, "waterZ", su.Count)
		if err = endNativePass(pass); err != nil {
			return err
		}
		pass = beginNativePass(e, r.views[35], nil)
		r.quad(pass, "column", su.Count)
		if err = endNativePass(pass); err != nil {
			return err
		}
	}
	if wet || rain {
		if rain {
			pass = e.BeginRenderPass(&wgpu.RenderPassDescriptor{
				ColorAttachments: []wgpu.RenderPassColorAttachment{{View: view, LoadOp: wgpu.LoadOpClear, StoreOp: wgpu.StoreOpStore}},
				DepthStencilAttachment: &wgpu.RenderPassDepthStencilAttachment{
					View: r.views[39], DepthLoadOp: wgpu.LoadOpLoad, DepthStoreOp: wgpu.StoreOpDiscard,
				},
			})
			r.quad(pass, "refractionWithRain", 1)
			r.quad(pass, "rain", cizici.RainDrawCount)
		} else {
			pass = beginNativePass(e, view, nil)
			r.quad(pass, "refraction", 1)
		}
		if err = endNativePass(pass); err != nil {
			return err
		}
	}
	if len(r.overlay) > 0 {
		if err := r.queue.WriteBuffer(r.buffers[50], 0, wgpu.ToBytes(r.overlay)); err != nil {
			return err
		}
		pass := e.BeginRenderPass(&wgpu.RenderPassDescriptor{ColorAttachments: []wgpu.RenderPassColorAttachment{{View: view, LoadOp: wgpu.LoadOpLoad, StoreOp: wgpu.StoreOpStore}}})
		r.quad(pass, "panel", uint32(len(r.overlay)/12))
		if err = endNativePass(pass); err != nil {
			return err
		}
	}
	cmd, err := e.Finish(nil)
	if err != nil {
		return err
	}
	defer cmd.Release()
	r.queue.Submit(cmd)
	if r.surface != nil {
		r.surface.Present()
	}
	return nil
}
