package main

import (
	"github.com/sunqirui1987/spx-nobody/internal/browser"
	"github.com/sunqirui1987/spx-nobody/src/cizici"
)

func run(face *cizici.Live, geometry cizici.Geometry) {
	browser.Run(face, geometry, programs)
}
