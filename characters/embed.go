package characters

import "embed"

//go:embed compiled/*.raw profiles/*.json rig/subjects/*/skin.png
var assets embed.FS
