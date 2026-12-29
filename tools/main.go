//go:build js || (darwin && cgo)

package main

import (
	_ "embed"
	"github.com/sunqirui1987/spx-nobody/src/cizici"
)

//go:embed skin.wgsl
var skin string

//go:embed tissue.wgsl
var tissue string

//go:embed mouth.wgsl
var mouth string

//go:embed strands.wgsl
var strands string

//go:embed liquid.wgsl
var liquid string

//go:embed rain.wgsl
var rain string

func newPortrait() (*cizici.Live, cizici.Geometry) { return cizici.MeasuredLive() }

//go:embed panel.wgsl
var panel string

var programs = common + skin + tissue + mouth + strands + liquid + rain + panel

//go:embed common.wgsl
var common string

var characterID = "nobody"

func main() {
	face, geometry := cizici.Character(selectedCharacter())
	run(face, geometry)
}
