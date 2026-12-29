# 测试与故障排查

[文档目录](README.md) · [验收标准](product.md#验收标准) · [构建与发布](build.md)

## 运行测试

在仓库根目录执行。`make check` 会生成共享代码并运行 `xgo test -count=1 -v ./characters ./src/...`。macOS 还会运行 `go test -count=1 -v ./tools`。`make build` 单独验证 Web 目标能否编译。

```sh
make check
make build
file .builds/web/portrait.wasm
```

离屏回归需要可用的 GPU 后端。构建 Web 静态目录无需打开浏览器。编译通过并不验证浏览器输入、真实窗口、声音或人物相似度。

### 自动化覆盖范围

| 测试 | 覆盖范围 |
| --- | --- |
| `TestProfiles` | 遍历内置配置，检查序列化、角色循环、头部坐标、采样数量和无效输入。 |
| `TestSkinAtlas`、`TestSculptMidline` | 检查预乘透明度、纹理层范围、坐标绑定和镜像雕刻的中线连续性。 |
| `TestReferenceTopology` | 在 Go 端生成网格，用固定摘要核对三角形索引、UV 与接缝映射。 |
| `TestAgeReference` | 从 8 到 90 岁按 0.001 岁采样，核对校准年龄、4 个形态权重和 7 个形态因子组成的 12 通道输出。 |
| `TestPigmentReference` | 核对第一张色素图在 `32 × 32` 规则 UV 网格上的双通道采样。 |
| `TestPortrait` | 检查头网格规模，并通过 GPU 离屏渲染验证四个参考年龄的画面中心有人脸、底边中央有衣物。 |
| `TestLivePortrait` | 检查缓冲布局、索引、毛发根部绑定、参考年龄权重，验证拾取、双抓取回弹、喷水闭眼、湿润、吹干和冷热响应。 |
| `TestQuality` | 验证长时间暂停被忽略，持续慢帧触发降档，稳定后恢复分辨率。 |
| `TestStageProfileRoundTrip` | 验证 SPX 帧时钟、换角时的场景状态、材质切换、滑块捕获、重置、导出和导入。 |
| `TestSelectorKeysAndChinese` | 验证键盘展开、取消、选择和中文界面字形。 |
| `TestMetalPortrait` | 检查 Metal 测量渲染在四个参考年龄下的画面中心，并在调整尺寸、喷水和下雨后再次验证可见人脸。 |
| `TestMetalProfiles` | 在原生离屏设备逐个绘制内置角色。对刘德华额外比较正常采样和采样越界的画面，检测整张肤色图失效。 |

对应源码见 [角色测试](../characters/data_test.xgo)、[拓扑](../src/kafes/kafa_test.xgo)、[数值与参考画面](../src/cizici/parity_test.xgo)、[实时交互](../src/cizici/scene_live_test.xgo)、[质量调节](../src/sayfa/quality_test.xgo)、[SPX 面板](../src/stage/stage_test.xgo) 和 [Metal](../tools/metal_darwin_test.go)。

## 两端手动验收

建议记录测试平台、浏览器或系统版本、角色 ID、展示年龄、窗口大小、缩放和是否启用轻量模式。对比时，先按 `0` 恢复镜头，把指针移到相同位置，保持光照、室温和工具一致。

| 步骤 | 操作与观察点 | 对应需求 |
| --- | --- | --- |
| 1. 启动 | 用 `make web` 和 `make mac` 检查首帧。默认角色为 Nobody。调整窗口后，头部比例、滑块和点击区域仍对齐。 | R1、R2、R6 |
| 2. 换角 | 把年龄调到 41 岁、室温调到 12 °C，选中手电筒。用菜单切换到刘德华再切回，检查工具、年龄、温度、镜头和背景。试一次键盘取消。 | R9、R12 |
| 3. 观察脸部 | 统一年龄后从正面、斜侧面检查眼距、鼻翼、眉毛、嘴角和下巴。观察一次完整眨眼，调整微笑幅度，确认眼球与牙齿无重影。 | R3、R12 |
| 4. 拉动与环境 | 在手部模式抓住脸颊并松开。依次开手电筒、喷水、吹风和降雨。改变室温后等待反应，再检查关闭工具后的状态。 | R4、R5 |
| 5. 平台输入 | Web 分别尝试快速双指捏合、延迟第二触点的双抓取和声音开关。Mac 检查触控板缩放、声音、窗口最小化及恢复。 | R2、R4、R5 |
| 6. 保存 | 改动三页参数和年龄，导出 JSON，重置后拖入。再拖入一份无效 JSON，当前角色应保留。 | R10 |
| 7. 新角色与发布 | 涉及拟合时用新 ID 生成角色并检查两端菜单。涉及发布时在部署子路径打开页面，验证首帧及静态文件。 | R7、R8、R11 |

## 读取 Metal 回归画面

在 Mac 上指定一个已存在且可写的目录。重跑会覆盖同名文件。

```sh
mkdir -p .builds/capture
PORTRAIT_CAPTURE="$PWD/.builds/capture" make check
```

`metal8.raw`、`metal24.raw`、`metal58.raw` 和 `metal90.raw` 是基础人像在四个参考年龄下的画面。`mac-nobody.raw`、`mac-andy.raw` 是对应内置配置启动的场景首帧。读取格式为 BGRA8，可见尺寸 1200 × 1080，每行按 256 字节对齐到 4,864 字节，相当于 1,216 像素。去掉行尾的 16 个填充像素再比较。

可选用 ImageMagick 转换为 PNG。

```sh
magick -size 1216x1080 -depth 8 BGRA:.builds/capture/mac-andy.raw \
  -crop 1200x1080+0+0 +repage -alpha off .builds/capture/andy.png
```

## 常见问题

| 症状 | 排查方向 |
| --- | --- |
| 找不到 `xgo` 或生成后的符号 | 检查 `xgo version`、`go version`，从仓库根目录用对应 Make 目标重新生成。浏览器适配层需在 `js/wasm` 目标环境中生成。 |
| 浏览器提示 WebGPU 不可用 | 使用支持 WebGPU 的浏览器访问本地地址。静态部署要使用 HTTPS，并把 Wasm 与运行时脚本放在页面同一目录。 |
| Web 服务提示端口被占用 | 用 `lsof -nP -iTCP:8787 -sTCP:LISTEN` 确认监听进程。已有 `make serve` 运行时，可直接访问它提供的地址。 |
| Wasm 无法实例化 | 检查 `portrait.wasm` 和 `wasm_exec.js` 是否来自同一次构建，确认静态服务返回的是文件本身。 |
| macOS 构建报 CGO 或 SDK 错误 | 检查 `xcode-select -p` 和本机 Apple 编译工具链。Makefile 使用 `CGO_ENABLED=1` 编译 Objective-C 桥接。 |
| `TestPortrait` 无法取得 GPU 适配器 | 在具有可用 WebGPU 原生后端和图形设备的环境中运行测试。 |
| 页面可用但没有喷水按钮 | 检查 URL 是否包含 `hafif=1` 或 `alet=0`。前者禁用喷水，后者隐藏整组工具。 |
| 同一角色看起来年龄不同 | 从菜单切换会保留当前年龄，直接启动或导入会读取配置年龄。先统一年龄再对比。 |
| 拟合时提示 `Need exactly one face` | 检查每张输入图是否只包含一张可识别的人脸，确认方向、清晰度和遮挡。可先只提供正脸，再逐张加入辅助照。 |
| JSON 导入失败 | 用 [Studio 示例](../docs/examples/studio.json)试导入。若示例正常，核对自己的 `name`、`subject`、[字段范围](characters.md#调整参数)和文件大小。 |
| 左上角显示「自定义」，菜单中没有新角色 | 拖放只在本次运行生效。将文件放在 `characters/profiles/` 并[重新构建](characters.md#加入角色菜单)。 |
| 正在编辑时看不到温度滑块 | 先按 `Esc` 关闭编辑器，再检查 URL 是否含 `alet=0`。 |
| 一端有轮廓却没有眉毛和鼻翼细节 | 核对 `Frame.chart`、绑定 52 的纹理数组、采样器和换角时的头部上传。继续检查窗口缩放后重建的绑定组。 |
| 稳定后画面变糊 | 记录窗口大小、慢帧比例和是否启用轻量模式，查看[动态分辨率规则](rendering.md#动态分辨率)。 |
