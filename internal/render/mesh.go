// Package render rasterizes the portrait mesh with WebGPU.
package render

import (
	"errors"
	"fmt"

	"github.com/cogentcore/webgpu/wgpu"
)

// Vertex contains clip-space XYZ (W=1), a user depth tag, linear RGB,
// diffuse intensity, RGB display gains and an additive white highlight.
type Vertex struct{ Position, Color, Gain [4]float32 }

const shader = `struct Out {
 @builtin(position) pos: vec4f,
 @location(0) base: vec4f,
 @location(1) gain: vec4f,
 @location(2) tag: f32,
}
@vertex fn vertex(@location(0) pos:vec4f, @location(1) base:vec4f, @location(2) gain:vec4f) -> Out {
 return Out(vec4f(pos.xyz, 1.0), base, gain, pos.w);
}
@fragment fn fragment(in:Out) -> @location(0) vec4f {
 let light = max(vec3f(0.0), in.base.xyz * in.base.w + vec3f(in.gain.w));
 return vec4f(in.gain.xyz * sqrt(light), in.tag);
}`

// Mesh owns a fixed index buffer and reusable render targets. Use one goroutine
// per Mesh, and call Close when finished. Pixels are returned in top-left order.
type Mesh struct {
	Adapter                     string
	device                      *wgpu.Device
	queue                       *wgpu.Queue
	pipeline                    *wgpu.RenderPipeline
	color                       *wgpu.Texture
	target, depth               *wgpu.TextureView
	vertices, indices, readback *wgpu.Buffer
	extent                      wgpu.Extent3D
	stride                      uint32
	count, vertexCount          int
	cleanup                     []func()
}

func (m *Mesh) keep(f func()) { m.cleanup = append(m.cleanup, f) }
func (m *Mesh) Close() {
	for i := len(m.cleanup) - 1; i >= 0; i-- {
		m.cleanup[i]()
	}
	m.cleanup = nil
}

func NewMesh(width, height, vertices int, indices []uint32) (*Mesh, error) {
	if width <= 0 || height <= 0 || width > 16384 || height > 16384 || vertices <= 0 || len(indices) == 0 || len(indices)%3 != 0 {
		return nil, errors.New("render: invalid mesh dimensions")
	}
	for _, i := range indices {
		if int(i) >= vertices {
			return nil, fmt.Errorf("render: index %d outside vertex buffer", i)
		}
	}
	m := &Mesh{extent: wgpu.Extent3D{Width: uint32(width), Height: uint32(height), DepthOrArrayLayers: 1}, stride: uint32((width*16 + 255) &^ 255), count: len(indices), vertexCount: vertices}
	if err := m.init(indices); err != nil {
		m.Close()
		return nil, err
	}
	return m, nil
}
func (m *Mesh) init(indices []uint32) error {
	instance := wgpu.CreateInstance(nil)
	if instance == nil {
		return errors.New("render: WebGPU unavailable")
	}
	m.keep(instance.Release)
	adapter, err := instance.RequestAdapter(&wgpu.RequestAdapterOptions{PowerPreference: wgpu.PowerPreferenceHighPerformance})
	if err != nil {
		return err
	}
	m.keep(adapter.Release)
	info := adapter.GetInfo()
	m.Adapter = info.BackendType.String()
	if info.Name != "" && info.Name != "0x0" {
		m.Adapter = info.Name + " / " + m.Adapter
	}
	if info.Name == "" {
		m.Adapter = "WebGPU"
	}
	d, err := adapter.RequestDevice(nil)
	if err != nil {
		return err
	}
	m.device = d
	m.keep(d.Release)
	m.queue = d.GetQueue()
	m.keep(m.queue.Release)
	mod, err := d.CreateShaderModule(&wgpu.ShaderModuleDescriptor{WGSLDescriptor: &wgpu.ShaderModuleWGSLDescriptor{Code: shader}})
	if err != nil {
		return err
	}
	defer mod.Release()
	attrs := make([]wgpu.VertexAttribute, 3)
	for i := range attrs {
		attrs[i] = wgpu.VertexAttribute{Format: wgpu.VertexFormatFloat32x4, Offset: uint64(i * 16), ShaderLocation: uint32(i)}
	}
	const color = wgpu.TextureFormatRGBA32Float
	const depth = wgpu.TextureFormatDepth32Float
	m.pipeline, err = d.CreateRenderPipeline(&wgpu.RenderPipelineDescriptor{
		Vertex:       wgpu.VertexState{Module: mod, EntryPoint: "vertex", Buffers: []wgpu.VertexBufferLayout{{ArrayStride: 48, StepMode: wgpu.VertexStepModeVertex, Attributes: attrs}}},
		Fragment:     &wgpu.FragmentState{Module: mod, EntryPoint: "fragment", Targets: []wgpu.ColorTargetState{{Format: color, WriteMask: wgpu.ColorWriteMaskAll}}},
		Primitive:    wgpu.PrimitiveState{Topology: wgpu.PrimitiveTopologyTriangleList, FrontFace: wgpu.FrontFaceCCW, CullMode: wgpu.CullModeNone},
		DepthStencil: &wgpu.DepthStencilState{Format: depth, DepthWriteEnabled: true, DepthCompare: wgpu.CompareFunctionLess, StencilFront: wgpu.StencilFaceState{Compare: wgpu.CompareFunctionAlways}, StencilBack: wgpu.StencilFaceState{Compare: wgpu.CompareFunctionAlways}},
		Multisample:  wgpu.MultisampleState{Count: 1, Mask: 0xffffffff},
	})
	if err != nil {
		return err
	}
	m.keep(m.pipeline.Release)
	for _, f := range []wgpu.TextureFormat{color, depth} {
		usage := wgpu.TextureUsageRenderAttachment
		if f == color {
			usage |= wgpu.TextureUsageCopySrc
		}
		texture, err := d.CreateTexture(&wgpu.TextureDescriptor{Size: m.extent, MipLevelCount: 1, SampleCount: 1, Dimension: wgpu.TextureDimension2D, Format: f, Usage: usage})
		if err != nil {
			return err
		}
		m.keep(texture.Release)
		view, err := texture.CreateView(nil)
		if err != nil {
			return err
		}
		m.keep(view.Release)
		if f == color {
			m.color = texture
			m.target = view
		} else {
			m.depth = view
		}
	}
	m.vertices, err = d.CreateBuffer(&wgpu.BufferDescriptor{Size: uint64(m.vertexCount) * 48, Usage: wgpu.BufferUsageVertex | wgpu.BufferUsageCopyDst})
	if err != nil {
		return err
	}
	m.keep(m.vertices.Release)
	m.indices, err = d.CreateBuffer(&wgpu.BufferDescriptor{Size: uint64(m.count) * 4, Usage: wgpu.BufferUsageIndex | wgpu.BufferUsageCopyDst})
	if err != nil {
		return err
	}
	m.keep(m.indices.Release)
	m.readback, err = d.CreateBuffer(&wgpu.BufferDescriptor{Size: uint64(m.stride) * uint64(m.extent.Height), Usage: wgpu.BufferUsageMapRead | wgpu.BufferUsageCopyDst})
	if err != nil {
		return err
	}
	m.keep(m.readback.Release)
	return m.queue.WriteBuffer(m.indices, 0, wgpu.ToBytes(indices))
}

// Draw fills dst with four floats per pixel (RGB and interpolated tag).
func (m *Mesh) Draw(vertices []Vertex, dst []float32) error {
	if len(m.cleanup) == 0 || len(vertices) != m.vertexCount || len(dst) != int(m.extent.Width*m.extent.Height)*4 {
		return errors.New("render: closed mesh or mismatched buffer size")
	}
	if err := m.queue.WriteBuffer(m.vertices, 0, wgpu.ToBytes(vertices)); err != nil {
		return err
	}
	enc, err := m.device.CreateCommandEncoder(nil)
	if err != nil {
		return err
	}
	defer enc.Release()
	pass := enc.BeginRenderPass(&wgpu.RenderPassDescriptor{ColorAttachments: []wgpu.RenderPassColorAttachment{{View: m.target, LoadOp: wgpu.LoadOpClear, StoreOp: wgpu.StoreOpStore}}, DepthStencilAttachment: &wgpu.RenderPassDepthStencilAttachment{View: m.depth, DepthLoadOp: wgpu.LoadOpClear, DepthStoreOp: wgpu.StoreOpDiscard, DepthClearValue: 1}})
	defer pass.Release()
	pass.SetPipeline(m.pipeline)
	pass.SetVertexBuffer(0, m.vertices, 0, uint64(m.vertexCount)*48)
	pass.SetIndexBuffer(m.indices, wgpu.IndexFormatUint32, 0, uint64(m.count)*4)
	pass.DrawIndexed(uint32(m.count), 1, 0, 0, 0)
	pass.End()
	if err = enc.CopyTextureToBuffer(m.color.AsImageCopy(), &wgpu.ImageCopyBuffer{Buffer: m.readback, Layout: wgpu.TextureDataLayout{BytesPerRow: m.stride, RowsPerImage: m.extent.Height}}, &m.extent); err != nil {
		return err
	}
	cmd, err := enc.Finish(nil)
	if err != nil {
		return err
	}
	defer cmd.Release()
	m.queue.Submit(cmd)
	size := uint64(m.stride) * uint64(m.extent.Height)
	done := make(chan wgpu.BufferMapAsyncStatus, 1)
	err = m.readback.MapAsync(wgpu.MapModeRead, 0, size, func(s wgpu.BufferMapAsyncStatus) { done <- s })
	if err != nil {
		return err
	}
	m.device.Poll(true, nil)
	if s := <-done; s != wgpu.BufferMapAsyncStatusSuccess {
		return fmt.Errorf("render: readback: %v", s)
	}
	data := wgpu.FromBytes[float32](m.readback.GetMappedRange(0, uint(size)))
	row := int(m.extent.Width) * 4
	for y := 0; y < int(m.extent.Height); y++ {
		copy(dst[y*row:][:row], data[y*int(m.stride)/4:][:row])
	}
	return m.readback.Unmap()
}
