# 架构与源码导航

[文档目录](README.md) · [人像模型](model.md) · [渲染与模拟](rendering.md)

## 从输入到画面

[共享入口](../tools/main.go)调用 `selectedCharacter` 选择配置，再由 `cizici.Character` 创建场景状态 `Live` 和初始几何数据 `Geometry`。构建时，Go 按 `js || (darwin && cgo)` 和文件后缀选择平台实现。两个平台各自管理 GPU 设备，共用 SPX 的帧调度逻辑。

```mermaid
flowchart TD
    A["角色 JSON、头部与共享数值表"] --> B["cizici.Character"]
    B --> C["Geometry 静态网格"]
    B --> D["Live 人像状态"]
    E["浏览器事件"] --> G["stage.Scene.Step"]
    F["AppKit 事件"] --> G
    G --> H["SPX 调度 OnUpdate"]
    H --> I["Panel 处理控件和换角"]
    I --> D
    D --> J["Live.Tick 帧参数"]
    I --> K["面板绘制数据"]
    C --> L["平台设备与共享 WGSL"]
    J --> L
    K --> L
    L --> M["WebGPU Canvas"]
    L --> N["Metal Surface"]
```

### SPX 负责什么

- [stage.Open](../src/stage/stage.xgo) 把场景注册为 `engine.Sprite`，绑定菜单并预加载下一个角色的头部模型。`Scene.Step` 将帧间隔限制在 0 至 0.1 秒，推进引擎时间并调用 `InternalUpdateFrame`。退出时 `Close` 注销精灵。
- `OnUpdate` 先应用已验证的导入配置，再把输入交给 [Panel](../src/stage/panel.xgo)。[角色选择器](../src/stage/selector.xgo)通过 SPX `UiNode` 事件切换头部和编辑器。控件捕获指针时，点击不会继续传给皮肤抓取。
- [共享输入映射](../src/sayfa/input.xgo)将剩余输入交给 `Live.Tick`。场景更新年龄、交互、气候与相机，返回[一帧的数据](gpu-layout.md)。`Panel.paint` 生成控件图元，平台渲染回调处理换角、导出和绘制。
- [字形生成器](../scripts/font/main.xgo)读取 SPX 提供的拉丁和基础中文字形，从 `src/stage/*.xgo` 和角色名称收集需要的字符。[panel.wgsl](../tools/panel.wgsl)在两端绘制同一面板。

### 切换头部时保留什么

[头部缓存](../src/cizici/measured.xgo)最多保留两个已装配的模型。换角时，场景替换拾取网格、角色配置、表情参数和肤色图层。平台后端将 `Panel.Replacement` 从静态顶点缓冲的起始位置写入，只更新头部顶点。

衣物、相机、背景、光源、环境和动画时钟保持不变。菜单切换保留展示年龄，导入 JSON 时则采用文件中的年龄。

## 坐标、相机与抓取

`src/sozlesme` 定义中心为 `(400, 360)` 的 **800 × 720** 逻辑参考视图。共享的 `sayfa.ViewHalfSize` 根据窗口宽高计算视窗半尺寸，等比换算窗口坐标，以高度 720 和宽度下限 480 为参考。`sayfa.ReadInput` 将两端的按键、按钮位和滚轮累积量转换成 `cizici.Input`。相机基向量、场景几何和水滴位置使用世界坐标，画布控件和拾取入口使用逻辑视图坐标。

`cizici.Surface.Step` 管理空闲、旋转、抓取、工具使用及参考界面操作等状态。拖动相机会更新偏航和俯仰目标角，`sayfa.Orbit` 对目标角使用带阻尼的更新，在释放时加入有限的滑动惯性。较高倍率下，输入移动的是有界平移量。滚轮和按键通过指数因子更新倍率，再调整平移以尽量保留指针下的观察点。

抓取开始时，`pickMesh` 从相机位置发出射线，扫描按当前年龄混合过的网格顶点，按沿射线距离及离轴距离选取锚点。抓取过程中复用该锚点，两端的实时循环都无需读回 GPU 深度图。指针位移沿相机的右、上方向换算为世界空间位移，再经随年龄变化的抓握系数限幅。主抓取用弹簧状态保存位移与速度，Web 的第二个触点有独立的抓取锚点和偏移。实时组织着色器由这两组锚点和位移构造软组织节点的局部约束。

## 温度与工具

`isi.Thermal` 用两个长度为 256 的循环数组保存每个 **50 ms** 槽位内的温度最低值和最高值。每项反应都有启动阈值、饱和阈值、延迟、上升时间、衰减时间和儿童倍率。冷、热、泛红、苍白、湿润、汗水、雾气、颤抖和雪等信号可以按各自的延迟逐步出现。暴露历史、年龄、喷水和吹风共同影响目标强度。

`Live.Tick` 将上述信号与相机、抓取、时间、年龄权重、眨眼和工具状态打包给 GPU。喷水开始时触发闭眼，持续按住时约每 **0.82 秒**触发一批水滴。湿润值在松开后逐步下降，吹风会加速蒸发。手电筒通过指针附近的屏幕空间光束同时照亮脸、毛发和背景。冷空气下的雾和雪由 GPU 实例化粒子表达，风会在瞄点附近推开粒子。

## 平台运行循环

### Web

[tools/index.html](../tools/index.html) 先检查 `navigator.gpu`，再经 `fetch` 加载 Wasm，用匹配的 `wasm_exec.js` 实例化 Go 程序。`internal/browser` 通过 `syscall/js` 申请适配器和设备、配置 WebGPU canvas、注册事件，使用 `requestAnimationFrame` 控制帧循环。Go 到 JavaScript 的每帧 uniform 上传复用一个 416 字节的 `Uint8Array`。场景完成首帧后显示 canvas 和控件。

Pointer Events 捕获拖动中的指针，取消或失焦时清理按钮和键盘状态。可见控件由共享面板绘制，DOM 保留键盘和辅助功能入口，再根据 `Live.Status` 更新标签和选择状态。Web Audio 在用户主动点击声音按钮后创建，用循环的程序噪声、带通滤波和增益生成环境、喷水和吹风声，页面不可见时暂停。

### 原生 macOS

macOS 使用共享入口嵌入的测量人像着色器模块。Go 在初始化时用 `runtime.LockOSThread` 保持 AppKit 操作在主线程。Objective-C 桥接创建 `NSWindow`、挂载 `CAMetalLayer`、注册鼠标、键盘和 JSON 拖放处理。`NSTimer` 以约 60 Hz 触发 `drawPortrait`。Go 每帧读一次 `PortraitInput` 快照，将尺寸、Retina 比例、输入状态、滚轮增量和控件变化转换成共享输入。窗口不可见或最小化时跳过绘制。

渲染器用 `cogentcore/webgpu/wgpu` 将 `CAMetalLayer` 建成 WebGPU surface，申请与 surface 兼容的设备，配置 FIFO 呈现。每帧获取当前 surface texture、创建视图、编码与提交命令、调用 `Present`，随后释放本帧资源。退出 AppKit 循环后释放深度附件、bind group、管线、缓冲和设备。初始化或渲染失败时由 AppKit 显示错误。

声音状态通过 [SoundMode](../src/stage/sound.xgo)选择环境和工具音效。JSON 的导入、导出分别经过 AppKit 拖放与系统保存对话框。平台实际交付差异见[产品范围](product.md#交付范围)。

## 修改入口

| 修改目标 | 先看这里 | 同步检查 |
| --- | --- | --- |
| 角色菜单、编辑器和中文面板 | [stage](../src/stage/)、[editor.xgo](../src/stage/editor.xgo) | [字形打包](../scripts/font/)、[面板着色器](../tools/panel.wgsl) |
| 照片拟合与资源导入 | [fit](../scripts/fit/)、[characters](../characters/)、[打包器](../scripts/characters/) | [角色数据验证](../characters/data_test.xgo)、[头部装配](../src/cizici/measured.xgo) |
| 年龄、抓握和气候 | [yas](../src/yas/)、[fizik](../src/fizik/)、[isi](../src/alet/isi/) | [scene.xgo](../src/cizici/scene.xgo)、[live.xgo](../src/cizici/live.xgo) |
| 视角、缩放、按键与像素预算 | [sayfa](../src/sayfa/)、[输入约定](../src/sozlesme/) | [Web 输入](../internal/browser/input.xgo)、[Mac 窗口](../tools/window_darwin.m) |
| GPU 布局、变形、光照与粒子 | [common.wgsl](../tools/common.wgsl)、[管线清单](rendering.md) | [浏览器设备](../internal/browser/device.xgo)、[原生设备](../tools/device_darwin.go) |
| Web 生命周期与音频 | [main_js.go](../tools/main_js.go)、[browser](../internal/browser/) | [页面加载](../tools/index.html)、[静态服务](../scripts/serve/) |
| Mac 窗口与事件 | [main_darwin.go](../tools/main_darwin.go)、[Objective-C 桥接](../tools/window_darwin.m) | [桥接声明](../tools/window_darwin.h)、[应用元数据](../tools/Info.plist) |
| 离屏参考与数值比对 | [cizici](../src/cizici/)、[ortak](../src/ortak/)、[render](../internal/render/) | [测试范围](testing.md) |

模型和行为在 `.xgo` 中维护，手写 Go 用于资源嵌入、平台选择和原生互操作。`xgo_autogen*.go` 是生成物。需要增加帧字段时，先核对 [GPU 数据布局](gpu-layout.md)，再同时修改两端的上传代码。
