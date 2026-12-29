# SPX Nobody

用 **XGo 和 SPX v4** 构建的实时 3D 人像，支持 Web 和原生 macOS。你可以拉动脸颊观察皮肤回弹，改变年龄、室温和光照，也可以在 Mac 上用自己的照片制作新角色。

[快速启动](#快速启动) · [常用操作](#常用操作) · [制作角色](#制作角色) · [开发与发布](#开发与发布) · [产品与技术文档](prd/README.md)

![Web 运行截图。左侧为 Nobody，右侧为刘德华，左上角可切换角色或打开捏脸面板。](docs/images/characters.jpg)

*左图为 Nobody（58 岁），右图为刘德华（46 岁）。两张图分别使用各自的启动年龄。运行中切换角色会保留当前年龄、镜头和环境。*

## 快速启动

准备 Go 1.26、XGo CLI 和 make，在仓库根目录任选一条命令。项目通过 [go.mod](go.mod) 引入 SPX，无需单独下载引擎源码。[安装工具链](prd/build.md#准备工具链)

| 平台 | 默认启动 Nobody | 直接启动刘德华 | 运行条件 |
| --- | --- | --- | --- |
| Web | `make web` | `make web CHARACTER=andy` | 支持 WebGPU 的浏览器 |
| 原生 macOS | `make mac` | `make mac CHARACTER=andy` | Apple 开发工具、macOS SDK 和 Metal |

**Web** 会自动打开[本地页面](http://127.0.0.1:8787/)。服务运行时，可直接访问 [Nobody](http://127.0.0.1:8787/?character=nobody)、[刘德华](http://127.0.0.1:8787/?character=andy) 或[轻量模式](http://127.0.0.1:8787/?character=andy&hafif=1)。轻量模式降低分辨率并停用喷水。按 `Ctrl+C` 停止服务。

**macOS** 会打开 `.builds/mac/SPX Nobody.app`。下次可直接从 Finder 启动。两个平台都能用左上角的下拉菜单切换角色，无需重新构建。

## 常用操作

| 想试什么 | 操作 |
| --- | --- |
| 看侧脸和皮肤细节 | 拖动背景旋转，滚轮缩放，放大到 1.92 倍后拖动平移。按 `0` 恢复视角。 |
| 看皮肤回弹 | 未选工具时拉住脸颊再松开。拖动底部年龄滑块，比较 8–90 岁的变化。 |
| 试光照和水膜 | 按 `1` 选手电筒、`2` 选喷水、`3` 选吹风机。按住主键或空格使用，再按同一数字切回手。 |
| 改变环境 | 左侧滑块调室温，右上角雨云按钮切换降雨，喇叭按钮开关声音。 |

[全部快捷键、手势和 Web 参数](prd/interaction.md)

## 制作角色

**先试一个现成造型。** 把仓库里的 [studio.json](docs/examples/studio.json) 拖进 Web 画布或 Mac 窗口。左上角会显示「自定义」，并打开「捏脸」面板。调整脸型、发型和细节，点击「导出配置」保存。[查看示例效果与保存方法](prd/characters.md#复用头部制作新造型)

要让新造型出现在下拉菜单里，将 JSON 保存到 `characters/profiles/` 后[重新构建](prd/characters.md#加入角色菜单)。多个造型可通过 `subject` 复用同一个头部模型。

**从照片建立独立头部。** 在装有 Apple 开发工具的 Mac 上，可以先用仓库里的[单人截图](docs/images/editor.jpg)跑通流程。请使用新 ID，重复生成会覆盖同名头部数据。

```sh
make character ID=demo_actor PHOTO=docs/images/editor.jpg
make web CHARACTER=demo_actor
```

制作自己的角色时，把两处 `demo_actor` 换成同一个新 ID，将 `PHOTO` 换成单人正脸照的实际路径，例如 `PHOTO="$HOME/Pictures/front.jpg"`。可另加侧转照和笑脸照，帮助校准五官和表情。

[照片与拟合步骤](prd/characters.md#从照片建立头部) · [参数表](prd/characters.md#调整参数) · [刘德华配置](characters/profiles/andy.json) · [实渲与参考照片](docs/images/andy-comparison.png)

## 开发与发布

- `make check` 运行角色、场景和离屏测试，在 macOS 上还会运行 Metal 回归测试。[测试与故障排查](prd/testing.md)
- `make build` 将 Web 静态文件写入 `.builds/web/`。已有本地服务时，构建完成后刷新页面即可。[部署到 GitHub Pages](prd/build.md#发布-web-版)
- 两端共用 [SPX 场景和控件](src/stage/)、[人像逻辑](src/cizici/)、[角色资源](characters/) 和 [WGSL 着色器](tools/)。Windows 原生版尚未实现。[架构与源码导航](prd/architecture.md)

## 来源与许可

Nobody 的 MIT 许可及 SPX 所带思源黑体字形的授权信息见 [NOTICE](NOTICE)。拟合生成的肤色图仍含可识别的面部信息，分享角色或发布站点前请核对图片和生成资源的授权范围。
