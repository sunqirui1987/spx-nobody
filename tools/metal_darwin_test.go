//go:build darwin && cgo

package main

import (
	"fmt"
	"github.com/cogentcore/webgpu/wgpu"
	"github.com/sunqirui1987/spx-nobody/characters"
	"github.com/sunqirui1987/spx-nobody/src/cizici"
	"github.com/sunqirui1987/spx-nobody/src/stage"
	"os"
	"path/filepath"
	"testing"
	"time"
)

func readPixels(t *testing.T, r *nativeRenderer) []byte {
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
	r, err := setupNative(nil, g)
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

// Run the same SPX entry point and control layer as the Web build.
func TestMetalProfiles(t *testing.T) {
	if testing.Short() {
		t.Skip("requires Metal")
	}
	dir := os.Getenv("PORTRAIT_CAPTURE")
	_, g := newPortrait()
	r, err := setupNative(nil, g)
	if err != nil {
		t.Fatal(err)
	}
	defer r.close()
	for id := characters.DefaultID; ; id = characters.Next(id) {
		face, geo := cizici.Character(id)
		if len(geo.Rest) != len(g.Rest) || len(geo.Index) != len(g.Index) {
			t.Fatal("rig mismatch", id)
		}
		if err = r.queue.WriteBuffer(r.buffers[1], 0, wgpu.ToBytes(geo.Rest)); err != nil {
			t.Fatal(err)
		}
		var frame []float32
		s := stage.Open(face, func(v []float32, p *stage.Panel) {
			v[72], v[73] = 2./3, 2./3
			r.overlay = p.Lines
			frame = append([]float32(nil), v...)
			err = r.draw(v, 1200, 1080, false)
		})
		s.Step(stage.Input{Width: 800, Height: 720, X: 400, Y: 360}, 1./60)
		s.Close()
		if err != nil {
			t.Fatal(err)
		}
		pixels := readPixels(t, r)
		if pixels[540*4864+600*4+2] < 60 {
			t.Fatal("empty subject", id)
		}
		if id == "andy" {
			// Keep the fitted shader active but move all chart samples out
			// of bounds. A lost or transparent texture used to pass the
			// nonempty-frame check while silently removing the eyebrows.
			frame[103] = 1e4
			if err = r.draw(frame, 1200, 1080, false); err != nil {
				t.Fatal(err)
			}
			untextured := readPixels(t, r)
			changed := 0
			for y := 300; y < 700; y++ {
				for x := 400; x < 800; x++ {
					offset := y*4864 + x*4 + 2
					delta := int(pixels[offset]) - int(untextured[offset])
					if delta > 25 || delta < -25 {
						changed++
					}
				}
			}
			if changed < 3000 {
				t.Fatalf("fitted skin texture missing: only %d changed pixels", changed)
			}
		}
		if dir != "" {
			if err = os.WriteFile(filepath.Join(dir, "mac-"+id+".raw"), pixels, 0644); err != nil {
				t.Fatal(err)
			}
		}
		if characters.Next(id) == characters.DefaultID {
			break
		}
	}
}
