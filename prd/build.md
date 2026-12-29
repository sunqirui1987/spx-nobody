# 构建与发布

[文档目录](README.md) · [操作与参数](interaction.md) · [测试与排查](testing.md)

在仓库根目录执行命令。用现有角色构建 Web 版只需要 Go、XGo 与 make。生成新头部才需要 Apple Vision。Mac 原生应用通过 CGO 使用 Apple 开发工具和 macOS SDK。

## 准备工具链

[go.mod](../go.mod) 声明 Go 1.26.0，使用 `github.com/goplus/spx/v4 v4.0.0`、`github.com/cogentcore/webgpu v0.23.0` 和 `golang.org/x/image v0.23.0`。界面使用的两份思源黑体子集来自 SPX v4.0.0，随仓库保存在 [scripts/font/assets/](../scripts/font/assets/)。生成字形时直接读取本地字体。

```sh
go version
xgo version
make --version
```

如果缺少 XGo，可按 [CI](../.github/workflows/pages.yml) 使用的版本安装。下面的环境变量在当前终端生效。

```sh
export XGO_VERSION=v1.6.2
export GOBIN="$(go env GOPATH)/bin"
go install "github.com/goplus/xgo/cmd/xgo@$XGO_VERSION"
export PATH="$GOBIN:$PATH"
export XGOROOT="$(go env GOMODCACHE)/github.com/goplus/xgo@$XGO_VERSION"
xgo version
```

首次构建需要下载尚未缓存的 Go 模块。运行 Web 版需要支持 WebGPU 的浏览器和回环地址或 HTTPS。GPU 离屏测试需要本机可用的图形设备。Mac 可用 `xcode-select -p` 和 `xcrun --show-sdk-path` 检查开发工具与 SDK。

## Make 目标

| 命令 | 产物与行为 |
| --- | --- |
| `make web` | 构建静态目录，启动回环服务并打开浏览器。按 `Ctrl+C` 停止服务。 |
| `make`、`make serve`、`make run` | 构建并启动同一个前台服务，在终端打印访问地址。 |
| `make build`、`make wasm` | 仅生成 `.builds/web/`，适合发布或在服务运行期间重建。 |
| `make mac` | 构建并打开 `.builds/mac/SPX Nobody.app`。 |
| `make character ID=my_actor PHOTO="/path/to/front.png"` | 在 Mac 上离线生成角色资源。输入、覆盖规则和可选照片见[制作角色](characters.md#从照片建立头部)。 |
| `make generate` | 准备角色数据和字形，再按依赖顺序将共享 XGo 包转换为 Go。 |
| `make check` | 生成共享代码，执行角色、场景和离屏测试。macOS 还执行 `go test -count=1 -v ./tools`。 |

`make web CHARACTER=andy` 和 `make mac CHARACTER=andy` 通过链接参数指定默认角色。修改源码后需要重新构建。若已有本地服务，可在另一个终端运行 `make build`，完成后刷新页面。Mac 应用已打开时，退出旧实例再启动新构建。

## 构建产物

[Makefile](../Makefile) 先运行 [角色打包器](../scripts/characters/main.xgo) 和 [字形生成器](../scripts/font/main.xgo)，再生成共享包和场景。Web 目标额外对 `internal/browser` 运行 `GOOS=js GOARCH=wasm xgo go`，最后按目标平台编译 `./tools`。

| 路径 | 内容 | 维护方式 |
| --- | --- | --- |
| `characters/profiles/`、`characters/rig/` | 角色配置、共享数值表、独立头部和肤色图 | 作为源数据保留，随角色提交 |
| `characters/compiled/` | 运行时缓冲区和字形，包含 Make 跟踪的生成标记 | 由构建生成。若删除或改名了源表，可用 `make -B generate` 强制重建并检查旧缓存。 |
| `xgo_autogen*.go` | 按包生成的 Go 文件 | 改对应的 `.xgo` 文件，避免直接编辑生成文件 |
| `.builds/web/` | `index.html`、`portrait.wasm`、`wasm_exec.js`、`NOTICE` | 一起发布。Wasm 与运行时脚本应来自同次构建。 |
| `.builds/serve-web` | [Go 静态服务](../scripts/serve/main.go) | 监听 `127.0.0.1:8787`。`-open` 请求系统打开浏览器。 |
| `.builds/mac/SPX Nobody.app` | `Contents/MacOS/SPXNobody`、[Info.plist](../tools/Info.plist) 和 `Resources/NOTICE` | 着色器和人像资源编入可执行文件。可在 Finder 再次打开应用。 |

## 发布 Web 版

**自托管**　运行 `make build`，将 `.builds/web/` 的内容放到同一个 HTTPS 目录。页面按相对路径请求 Wasm 和运行时脚本，可以部署在站点子目录。只需静态文件，不需要在服务器上运行场景或拟合工具。

**GitHub Pages**

1. 在仓库的 **Settings → Pages → Build and deployment → Source** 选择 **GitHub Actions**。
2. 推送到 `main`，或在 **Actions → Deploy GitHub Pages** 选择 `main` 手动运行。[工作流](../.github/workflows/pages.yml)在 Ubuntu 上安装工具链，执行 `make build`，上传 `.builds/web/`。
3. 部署任务只在 `refs/heads/main` 上运行。打开 `github-pages` 环境显示的站点地址，确认首帧、角色切换和页面刷新均正常。

发布前另跑[回归测试](testing.md)。当前 Pages 工作流只构建和发布 Web 版，不执行 GPU 回归测试，也不生成 Mac 应用。
