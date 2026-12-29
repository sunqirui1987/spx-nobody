//go:build darwin && cgo

package main

import (
	"fmt"
	"github.com/cogentcore/webgpu/wgpu"
	"github.com/sunqirui1987/spx-nobody/src/cizici"
	"os"
	"path/filepath"
	"testing"
	"time"
)

func readPixels(t *testing.T, r *metalRenderer) []byte {
	t.Helper()
	w, h := r.config.Width, r.config.Height
	stride := (4*w + 255) &^ 255
	size := uint64(stride) * uint64(h)
	buf, err := r.device.CreateBuffer(&wgpu.BufferDescriptor{Usage: wgpu.BufferUsageMapRead | wgpu.BufferUsageCopyDst, Size: size})
	if err != nil {
		t.Fatal(err)
	}
	defer buf.Release()
	e, err := r.device.CreateCommandEncoder(nil)
	if err != nil {
		t.Fatal(err)
	}
	defer e.Release()
	err = e.CopyTextureToBuffer(&wgpu.ImageCopyTexture{Texture: r.offscreen, Aspect: wgpu.TextureAspectAll}, &wgpu.ImageCopyBuffer{Buffer: buf, Layout: wgpu.TextureDataLayout{BytesPerRow: stride, RowsPerImage: h}}, &wgpu.Extent3D{Width: w, Height: h, DepthOrArrayLayers: 1})
	if err != nil {
		t.Fatal(err)
	}
	cmd, err := e.Finish(nil)
	if err != nil {
		t.Fatal(err)
	}
	defer cmd.Release()
	r.queue.Submit(cmd)
	var status wgpu.BufferMapAsyncStatus
	if err = buf.MapAsync(wgpu.MapModeRead, 0, size, func(s wgpu.BufferMapAsyncStatus) { status = s }); err != nil {
		t.Fatal(err)
	}
	r.device.Poll(true, nil)
	if status != wgpu.BufferMapAsyncStatusSuccess {
		t.Fatalf("readback %v", status)
	}
	out := append([]byte(nil), buf.GetMappedRange(0, uint(size))...)
	if err = buf.Unmap(); err != nil {
		t.Fatal(err)
	}
	return out
}
func TestMetalPortrait(t *testing.T) {
	if testing.Short() {
		t.Skip("requires Metal")
	}
	face, g := newPortrait()
	r, err := setupMetal(nil, g)
	if err != nil {
		t.Fatal(err)
	}
	defer r.close()
	const dt = 1. / 60
	dir := os.Getenv("PORTRAIT_CAPTURE")
	for _, age := range []int{58, 8, 24, 90} {
		face.Tick(cizici.Input{Reset: true}, dt)
		face.SetAge(float64(age), true)
		v := face.Tick(cizici.Input{X: 400, Y: 360}, dt)
		v[72], v[73], v[74], v[75] = 2./3, 2./3, 400, 360
		if err = r.draw(v, 1200, 1080, false); err != nil {
			t.Fatal(err)
		}
		b := readPixels(t, r)
		if b[540*4864+600*4+2] < 60 {
			t.Fatalf("missing face at %d", age)
		}
		if dir != "" {
			if err = os.WriteFile(filepath.Join(dir, fmt.Sprintf("metal%d.raw", age)), b, 0644); err != nil {
				t.Fatal(err)
			}
		}
	}
	start := time.Now()
	for i := 0; i < 16; i++ {
		v := face.Tick(cizici.Input{X: 400, Y: 360, Tool: 2, Space: true}, dt)
		v[72], v[73], v[74], v[75] = 1, 1, 400, 360
		if err = r.draw(v, 800, 720, true); err != nil {
			t.Fatal(err)
		}
	}
	b := readPixels(t, r)
	if b[360*3328+400*4+2] < 50 {
		t.Fatal("missing face after resize and splash")
	}
	t.Logf("16 wet frames including resize: %s", time.Since(start))
}
