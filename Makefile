.DEFAULT_GOAL := serve
export GOFLAGS := -buildvcs=false

WEB_DIR := .builds/web
WEB_SERVER := .builds/serve-web
MAC_APP := .builds/mac/SPX Nobody.app

.PHONY: check generate build web run serve wasm mac

check: generate
	xgo test -count=1 -v ./src/...

generate:
	xgo go ./internal/anatomy ./src/sozlesme ./src/yontu ./src/yas ./src/doku ./src/su
	xgo go ./src/ortak
	xgo go ./src/alet/... ./src/fizik ./src/giysi ./src/goz ./src/hucre ./src/kafes ./src/kil ./src/sayfa
	xgo go ./src/cizici

wasm: generate
	GOOS=js GOARCH=wasm xgo go ./internal/browser
	mkdir -p "$(WEB_DIR)"
	GOOS=js GOARCH=wasm go build -o "$(WEB_DIR)/portrait.wasm" ./tools
	sed "s/__PORTRAIT_WASM_BYTES__/$$(wc -c < "$(WEB_DIR)/portrait.wasm" | tr -d '[:space:]')/" tools/index.html > "$(WEB_DIR)/index.html"
	cp "$$(go env GOROOT)/lib/wasm/wasm_exec.js" NOTICE "$(WEB_DIR)/"

build: wasm

$(WEB_SERVER): scripts/serve/main.go go.mod
	mkdir -p "$(@D)"
	go build -o "$@" ./scripts/serve

web: wasm $(WEB_SERVER)
	"$(WEB_SERVER)" -open -dir "$(WEB_DIR)"

run: serve
serve: wasm $(WEB_SERVER)
	"$(WEB_SERVER)" -dir "$(WEB_DIR)"

mac: generate
	mkdir -p "$(MAC_APP)/Contents/MacOS"
	cp tools/Info.plist "$(MAC_APP)/Contents/"
	GOOS=darwin CGO_ENABLED=1 go build -o "$(MAC_APP)/Contents/MacOS/SPXNobody" ./tools
	open "$(MAC_APP)"
