.DEFAULT_GOAL := serve
export GOFLAGS := -buildvcs=false

WEB_DIR := .builds/web
WEB_SERVER := .builds/serve-web
MAC_APP := .builds/mac/SPX Nobody.app

.PHONY: check generate build web run serve wasm mac

CHARACTER ?= nobody
CHARACTER_FLAGS := -X main.characterID=$(CHARACTER)
RIG_SOURCES := $(wildcard characters/rig/*/*.csv characters/rig/skin/*/*.csv characters/rig/subjects/*/*.csv)
characters/compiled/.ready: $(RIG_SOURCES) scripts/characters/main.xgo
	xgo go ./scripts/characters
	go run ./scripts/characters
	touch "$@"

.PHONY: character
character:
	@test -n "$(ID)" && test -f "$(PHOTO)" || { echo 'make character ID=my_actor PHOTO="/path/to/photo.png"'; exit 1; }
	mkdir -p .builds
	clang -fobjc-arc -framework Foundation -framework Vision scripts/fit/vision/points.m -o .builds/face-points
	.builds/face-points "$(PHOTO)" > .builds/landmarks.csv
	xgo go ./scripts/fit
	go run ./scripts/fit "$(ID)" "$(PHOTO)" .builds/landmarks.csv "$(SIDE)" "$(SMILE)"

check: generate
	xgo test -count=1 -v ./characters ./src/...
ifeq ($(shell go env GOOS),darwin)
	go test -count=1 -v ./tools
endif

characters/compiled/.type: scripts/font/main.xgo go.mod $(wildcard src/stage/*.xgo characters/profiles/*.json)
	xgo go ./scripts/font
	go run ./scripts/font "$$(go list -m -f '{{.Dir}}' github.com/goplus/spx/v4)"
	touch "$@"

generate: characters/compiled/.ready characters/compiled/.type
	xgo go ./characters ./src/sozlesme ./src/yontu ./src/yas ./src/doku ./src/su
	xgo go ./src/ortak
	xgo go ./src/alet/... ./src/fizik ./src/giysi ./src/goz ./src/hucre ./src/kafes ./src/kil ./src/sayfa
	xgo go ./src/cizici
	xgo go ./src/stage

wasm: generate
	GOOS=js GOARCH=wasm xgo go ./internal/browser
	mkdir -p "$(WEB_DIR)"
	GOOS=js GOARCH=wasm go build -ldflags "$(CHARACTER_FLAGS)" -o "$(WEB_DIR)/portrait.wasm" ./tools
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
	mkdir -p "$(MAC_APP)/Contents/MacOS" "$(MAC_APP)/Contents/Resources"
	cp NOTICE "$(MAC_APP)/Contents/Resources/"
	cp tools/Info.plist "$(MAC_APP)/Contents/"
	GOOS=darwin CGO_ENABLED=1 go build -ldflags "$(CHARACTER_FLAGS)" -o "$(MAC_APP)/Contents/MacOS/SPXNobody" ./tools
	open "$(MAC_APP)"
