package cizici

import (
	"image"
	"image/color"

	"golang.org/x/image/font"
	"golang.org/x/image/font/basicfont"
	"golang.org/x/image/math/fixed"
)

func drawLabel(dst *image.RGBA, x, y int, text string, ink color.RGBA) {
	d := font.Drawer{
		Dst: dst, Src: image.NewUniform(ink),
		Face: basicfont.Face7x13, Dot: fixed.P(x, y),
	}
	d.DrawString(text)
}
