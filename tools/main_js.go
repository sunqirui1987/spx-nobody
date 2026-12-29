package main

import (
	"github.com/sunqirui1987/spx-nobody/characters"
	"github.com/sunqirui1987/spx-nobody/internal/browser"
	"github.com/sunqirui1987/spx-nobody/src/cizici"
	"syscall/js"
)

func run(face *cizici.Live, geometry cizici.Geometry) {
	browser.Run(face, geometry, programs)
}

func selectedCharacter() string {
	q := js.Global().Get("URLSearchParams").New(js.Global().Get("location").Get("search"))
	if id := q.Call("get", "character"); id.Truthy() {
		if _, err := characters.Load(id.String()); err == nil {
			return id.String()
		}
	}
	return characterID
}
