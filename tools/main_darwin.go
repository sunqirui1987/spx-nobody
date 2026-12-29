package main

/*
#cgo CFLAGS: -fobjc-arc
#cgo LDFLAGS: -framework Cocoa -framework QuartzCore
#include <stdlib.h>
#include "window_darwin.h"
*/
import "C"

import (
	"math"
	"runtime"
	"time"
	"unsafe"

	"github.com/sunqirui1987/spx-nobody/src/cizici"
	"github.com/sunqirui1987/spx-nobody/src/sayfa"
)

func init() {
	runtime.LockOSThread()
}

var desktop struct {
	face     *cizici.Live
	renderer *metalRenderer
	last     time.Time
	keys     map[string]bool
	quality  sayfa.Quality
	err      error
}

var macKeys = [...]string{
	"KeyR", "Home", "Digit0", "Space", "KeyH", "Digit1", "Digit2", "Digit3",
	"ArrowRight", "ArrowLeft", "ArrowDown", "ArrowUp", "Equal", "Minus", "ShiftLeft",
}

func run(face *cizici.Live, geometry cizici.Geometry) {
	age, temperature, _, _ := face.Status()
	layer := C.openPortraitWindow(C.double(age), C.double(temperature))
	renderer, err := setupMetal(layer, geometry)
	if err != nil {
		showRenderError(err)
		return
	}
	defer renderer.close()
	desktop.face = face
	desktop.renderer = renderer
	desktop.keys = make(map[string]bool, len(macKeys))
	C.runPortraitWindow()
	if desktop.err != nil {
		showRenderError(desktop.err)
	}
}

//export drawPortrait
func drawPortrait() {
	input := C.readPortraitInput()
	width, height := float64(input.width), float64(input.height)
	if input.visible == 0 || width < 1 || height < 1 {
		return
	}
	face, renderer := desktop.face, desktop.renderer
	now := time.Now()
	dt := math.Min(.1, now.Sub(desktop.last).Seconds())
	if desktop.last.IsZero() {
		dt = 1. / 60
	}
	desktop.last = now

	if input.ageChanged != 0 {
		face.SetAge(float64(input.age), false)
	}
	if input.temperatureChanged != 0 {
		face.Temperature(float64(input.temperature))
	}
	if input.tool != 0 {
		face.ToggleTool(int(input.tool))
	}
	if input.home != 0 {
		face.Home()
	}
	for bit, key := range macKeys {
		desktop.keys[key] = uint32(input.keys)&(1<<bit) != 0
	}
	halfX, halfY := sayfa.ViewHalfSize(width, height)
	x := 400 + (2*float64(input.x)/width-1)*halfX
	y := 360 + (2*float64(input.y)/height-1)*halfY
	wheel := float64(input.wheel)
	frame := face.Tick(sayfa.ReadInput(x, y, int(input.buttons), desktop.keys, &wheel, dt), dt)
	desktop.quality.Sample(dt)
	ratio := math.Min(math.Max(1.5, float64(input.scale)), math.Sqrt(desktop.quality.Pixels()/(width*height)))
	pixelWidth := uint32(math.Max(1, math.Round(width*ratio)))
	pixelHeight := uint32(math.Max(1, math.Round(height*ratio)))
	frame[72], frame[73] = float32(2*halfX/float64(pixelWidth)), float32(2*halfY/float64(pixelHeight))
	frame[74], frame[75] = float32(halfX), float32(halfY)
	if err := renderer.draw(frame, pixelWidth, pixelHeight, input.raining != 0); err != nil {
		desktop.err = err
		C.closePortraitWindow()
		return
	}
	age, temperature, tool, hidden := face.Status()
	var controlsHidden C.int
	if hidden {
		controlsHidden = 1
	}
	C.updatePortraitControls(C.double(age), C.double(temperature), C.int(tool), controlsHidden)
}

func showRenderError(err error) {
	message := C.CString(err.Error())
	defer C.free(unsafe.Pointer(message))
	C.showPortraitError(message)
}
