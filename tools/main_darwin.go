//go:build cgo

package main

/*
#cgo darwin CFLAGS: -fobjc-arc
#cgo darwin LDFLAGS: -framework Cocoa -framework QuartzCore -framework AVFoundation
#include <stdlib.h>
#include "window_darwin.h"
*/
import "C"

import (
	"flag"
	"fmt"
	"github.com/cogentcore/webgpu/wgpu"
	"github.com/sunqirui1987/spx-nobody/src/cizici"
	"github.com/sunqirui1987/spx-nobody/src/sayfa"
	"github.com/sunqirui1987/spx-nobody/src/stage"
	"math"
	"runtime"
	"time"
	"unsafe"
)

func init() { runtime.LockOSThread() }
func selectedCharacter() string {
	flag.StringVar(&characterID, "character", characterID, "character profile")
	flag.Parse()
	return characterID
}

var desktop struct {
	scene         *stage.Scene
	renderer      *nativeRenderer
	last          time.Time
	keys          map[string]bool
	quality       sayfa.Quality
	width, height uint32
	mode          int
	err           error
}

func run(face *cizici.Live, geometry cizici.Geometry) {
	layer := C.openPortraitWindow()
	if layer == nil {
		showRenderError(fmt.Errorf("cannot create native window"))
		return
	}
	renderer, err := setupNative(layer, geometry)
	if err != nil {
		showRenderError(err)
		return
	}
	defer renderer.close()
	desktop.renderer = renderer
	desktop.keys = make(map[string]bool, len(stage.Keys))
	desktop.scene = stage.Open(face, render)
	defer desktop.scene.Close()
	C.runPortraitWindow()
	C.playEnvironment(nil, 0)
	if desktop.err != nil {
		showRenderError(desktop.err)
	}
}

//export loadPortraitProfile
func loadPortraitProfile(data unsafe.Pointer, size C.int) {
	if err := desktop.scene.LoadProfile(C.GoBytes(data, size)); err != nil {
		message := C.CString(err.Error())
		defer C.free(unsafe.Pointer(message))
		C.profileError(message)
	}
}

func render(v []float32, panel *stage.Panel) {
	if panel.Export != nil {
		message := C.CString(string(panel.Export))
		C.exportProfile(message)
		C.free(unsafe.Pointer(message))
		panel.Export = nil
	}
	mode := panel.SoundMode(v)
	if mode != desktop.mode {
		desktop.mode = mode
		if mode == 0 {
			C.playEnvironment(nil, 0)
		} else {
			wav := stage.Environment(mode)
			C.playEnvironment(unsafe.Pointer(&wav[0]), C.int(len(wav)))
		}
	}
	v[72], v[73] = 2*v[74]/float32(desktop.width), 2*v[75]/float32(desktop.height)
	if panel.Replacement != nil {
		if err := desktop.renderer.queue.WriteBuffer(desktop.renderer.buffers[1], 0, wgpu.ToBytes(panel.Replacement)); err != nil {
			desktop.err = err
			C.closePortraitWindow()
			return
		}
		panel.Replacement = nil
	}
	desktop.renderer.overlay = panel.Lines
	if err := desktop.renderer.draw(v, desktop.width, desktop.height, panel.Rain); err != nil {
		desktop.err = err
		C.closePortraitWindow()
	}
}

//export drawPortrait
func drawPortrait() {
	input := C.readPortraitInput()
	w, h := float64(input.width), float64(input.height)
	if input.visible == 0 || w < 1 || h < 1 {
		desktop.last = time.Time{}
		return
	}
	now := time.Now()
	dt := now.Sub(desktop.last).Seconds()
	if desktop.last.IsZero() {
		dt = 1. / 60
	}
	desktop.last = now
	for bit, key := range stage.Keys {
		desktop.keys[key] = uint32(input.keys)&(1<<bit) != 0
	}
	hx, hy := sayfa.ViewHalfSize(w, h)
	desktop.quality.Sample(dt)
	ratio := math.Min(math.Max(1.5, float64(input.scale)), math.Sqrt(desktop.quality.Pixels()/(w*h)))
	desktop.width = uint32(math.Max(1, math.Round(w*ratio)))
	desktop.height = uint32(math.Max(1, math.Round(h*ratio)))
	desktop.scene.Step(stage.Input{Width: w, Height: h, X: 400 + (2*float64(input.x)/w-1)*hx, Y: 360 + (2*float64(input.y)/h-1)*hy, Wheel: float64(input.wheel), Buttons: int(input.buttons), Keys: desktop.keys}, dt)
}
func showRenderError(err error) {
	message := C.CString(err.Error())
	defer C.free(unsafe.Pointer(message))
	C.showPortraitError(message)
}
