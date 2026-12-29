# SPX Nobody

SPX Nobody 用 XGo 实现一个可交互的实时 3D 人像。你可以改变年龄和室温，拉动皮肤，旋转相机，或使用手电筒、喷水和吹风机。年龄、抓取和温度变化会影响模型几何、肤质及表情。

完整的产品需求、XGo 实现、测量数据格式、GPU 管线与验收标准见 [PRD.md](PRD.md)。

## 启动

在仓库根目录运行。

```sh
make web
make mac
make check
```

| 命令 | 用途 |
| --- | --- |
| `make web` | 编译 WebAssembly，启动开发服务，并打开默认浏览器。访问地址为 [http://127.0.0.1:8787/](http://127.0.0.1:8787/)。终端按 `Ctrl+C` 结束服务。 |
| `make mac` | 构建并打开原生应用 `.builds/mac/SPX Nobody.app`。 |
| `make build` 或 `make wasm` | 将可部署的 Web 静态文件写入 `.builds/web/`。 |
| `make serve`、`make run` 或 `make` | 构建 Web 产物并启动前台服务，在终端打印访问地址。 |
| `make check` | 运行共享实现与 GPU 离屏回归测试。 |

构建使用 Go 1.26.0、XGo CLI 和 `make`。`make mac` 另外使用 Apple C 编译工具链与 macOS SDK。Web 运行需要支持 WebGPU 的浏览器，静态部署使用 HTTPS。本地启动器由 Go 标准库实现，独立于 Web 和原生应用产物。

## 交互

初始年龄为 58 岁，室温为 21 °C。两个滑块分别覆盖 8–90 岁和 −15–45 °C。

| 操作 | 效果 |
| --- | --- |
| 拖动脸部 | 拉动皮肤，松开后回弹。Web 支持两个独立触点。 |
| 拖动背景，或按住右键拖动 | 旋转视角。放大后可平移。 |
| 滚轮、`=`、`-` 或触控板缩放 | 以指针位置为参照缩放。 |
| `1`、`2`、`3` | 选择手电筒、喷水、吹风机。按住鼠标主键或空格使用。 |
| `0` 或 `Home` | 恢复初始视角。 |
| 界面的降雨按钮 | 切换 3D 场景降雨。 |
| `R`、`H` | 分别重置场景、切换控件显示。 |

Web 可用查询参数设置初始状态。例如 [24 岁与轻量模式](http://127.0.0.1:8787/?yas=24&hafif=1)。全部参数和手势说明见 [PRD 的交互章节](PRD.md#交互与网页参数)。

## 架构

`./tools` 是两端共用的编译入口。Go 通过 `_js.go` 和 `_darwin.go` 后缀选择平台代码。XGo 负责生成共享场景与模型的 Go 源码，WGSL 负责 GPU 计算和着色。

| 路径 | 职责 |
| --- | --- |
| `src/` | XGo 场景、控制笼、年龄形变、材料、相机、交互和温度响应。 |
| `internal/anatomy/` | 测量数据包及读取逻辑。 |
| `internal/browser/` | WebGPU、浏览器事件、DOM 控件、音频与 Web 人像求解调度。 |
| `tools/` | 双端入口、着色器、Web 页面，以及 macOS 的 AppKit 和 Metal 适配。 |
| `internal/render/` | 用于回归测试和静态输出的离屏 GPU 渲染。 |
| `scripts/serve/`、`scripts/pack/` | Go 静态文件服务和 XGo 数值数据打包工具。 |

两端从内嵌测量数据组装人像，共用 XGo 场景、逻辑坐标、组织与水体的帧调度及 WGSL 着色器。Web 以 `GOOS=js GOARCH=wasm` 编译，使用浏览器 WebGPU。macOS 以 `GOOS=darwin CGO_ENABLED=1` 编译，使用 Metal 后端绘制在 AppKit 窗口中。

## GitHub Pages

仓库的 **Settings → Pages → Build and deployment → Source** 选择 **GitHub Actions** 后，推送到 `main` 会自动执行 `make build`，并发布 `.builds/web/` 中的 Web 应用。也可以在 **Actions → Deploy GitHub Pages** 手动运行 `main` 上的工作流。部署成功后，工作流的 `github-pages` 环境会显示站点地址。 [GitHub Pages 配置说明](https://docs.github.com/en/pages/getting-started-with-github-pages/configuring-a-publishing-source-for-your-github-pages-site)

## 测试与许可

`make check` 检查拓扑、年龄响应、色素参考、离屏覆盖、实时场景和动态分辨率。各平台的验证步骤见 [PRD 的测试与排查章节](PRD.md#测试与排查)。

Nobody 的 MIT 许可和版权声明见 [NOTICE](NOTICE)。
