# 角色制作指南

[文档目录](README.md) · [人像模型与数据](model.md) · [测试与排查](testing.md)

## 选择制作方式

| 目标 | 做法 | 需要保存的文件 |
| --- | --- | --- |
| 调整五官、发型、肤色或微笑 | [复用头部，导出造型](#复用头部制作新造型) | 一个 JSON 文件 |
| 让新造型出现在角色菜单 | [把配置编入应用](#加入角色菜单) | `characters/profiles/<id>.json` |
| 为另一个人建立独立的脸型和肤色 | [用照片拟合新头部](#从照片建立头部) | 角色 JSON 和 `characters/rig/subjects/<id>/` 下的四个文件 |

以 [studio.json](../docs/examples/studio.json) 为例，三个名称各有用途。

| 来源 | 示例 | 决定什么 |
| --- | --- | --- |
| 文件名去掉扩展名 | `studio` | 编入应用后的角色 ID，可用 `CHARACTER=studio` 启动 |
| `name` | `Studio` | 角色菜单中的显示名 |
| `subject` | `nobody` | 复用 Nobody 的头部模型。修改 `name` 或 `gender` 不会改变脸型。 |

## 复用头部制作新造型

不需要准备照片。启动 Web 或 Mac 版，把仓库中的 [docs/examples/studio.json](../docs/examples/studio.json) 拖到画面上。左上角会显示「自定义」，编辑器自动展开，底部年龄变为 **36 岁**。

![拖入 studio.json 后的实际画面，左上角显示自定义，颧骨为 1.5，鼻梁为 −1.2，肤色为 15%，瞳色为 68%。](../docs/images/editor.jpg)

1. 在「脸型」页调节颧骨和鼻梁，拖动背景观察侧面。再到「发型」和「细节」页调整头发、眉毛与微笑。
2. 选择希望保存的年龄，点击「导出配置」。当前展示年龄会写入 `age`。切换角色前先导出要保留的修改。
3. 点击「重置」，再拖入刚导出的文件，核对造型和年龄。如果只想在当前会话试用，到这里就完成了。

导出的 JSON 引用已编入应用的头部，不包含照片、网格或纹理。单个文件最多 65,536 字节。未知字段和越界参数会触发校验错误，当前角色保持不变。[查看解析规则](../characters/data.xgo)

### 加入角色菜单

在仓库根目录执行以下命令，把示例作为一个新菜单项。若使用自己导出的配置，请将第一行的源文件换成导出文件，并确认目标文件名尚未使用。

```sh
cp -n docs/examples/studio.json characters/profiles/studio.json
make web CHARACTER=studio
```

Mac 版使用 `make mac CHARACTER=studio`。重新构建后，左上角显示配置中的 `Studio`，下拉菜单中仍可选择 Nobody 和刘德华。如果已经运行了 Web 服务，可在另一个终端执行 `make build CHARACTER=studio`，然后刷新不带 `character` 参数的页面。

![重新构建后，Studio 与 Nobody、刘德华一起出现在角色下拉菜单中。](../docs/images/studio-menu.png)

要保留同一个人的多个造型，给每个 JSON 使用不同的文件名和 `name`，保留原来的 `subject`。`cp -n` 会跳过已存在的同名文件。

## 从照片建立头部

在装有 Apple 开发工具的 Mac 上运行拟合命令。生成资源后，Web 和 Mac 构建都可以直接使用它们，无需原始照片。

| 输入 | 如何选择 | 在拟合中起什么作用 |
| --- | --- | --- |
| `PHOTO`，必需 | 方向已摆正的正脸 PNG 或 JPEG，双眼、眉毛、唇缘和下颌清楚，避免强阴影与遮挡 | 确定面部轮廓和肤色分布。肤色图只从这张照片采样。 |
| `SIDE`，可选 | 同一个人稍微侧转、嘴角放松的照片 | 校正唇部、鼻部、眉毛和轮廓的位置，减少正脸照中笑容对静息形状的影响。 |
| `SMILE`，可选 | 同一个人的笑脸，眼睑和嘴角可见 | 估计嘴角外移、上提、唇间开合和眼裂收窄量。省略时采用通用值。 |

每张照片都应只包含一张可识别的人脸。三张照片无需相同尺寸。ID 以小写英文字母开头，后续允许小写英文字母、数字、下划线和短横线。`nobody` 保留给基础测量头部。

> **重复使用同一 ID 会覆盖该头部的四个拟合文件，并保留已有 JSON。** 所有引用这个 `subject` 的造型都会受影响。需要保留两个版本时，请换一个新 ID。

```sh
make character ID=my_actor PHOTO="/path/to/front.jpg" \
  SIDE="/path/to/relaxed.jpg" SMILE="/path/to/smile.jpg"
make web CHARACTER=my_actor
```

只有正脸时，删去 `SIDE` 和 `SMILE`。命令会创建 `characters/rig/subjects/my_actor/`。若对应 JSON 尚不存在，还会创建 `characters/profiles/my_actor.json`，默认年龄 32 岁。可在构建前改写 `name`，并确认 `subject` 指向新目录。

### 四个生成文件

| 文件 | 内容 | 什么时候检查 |
| --- | --- | --- |
| [landmarks.csv](../characters/rig/subjects/andy/landmarks.csv) | 正脸具名标记点，坐标相对图像宽高归一化 | 两眼、鼻翼或嘴角偏离时，先核对原图方向及标记。只改这份记录不会自动重算网格。 |
| [head.csv](../characters/rig/subjects/andy/head.csv) | 165,855 个顶点的 XYZ 坐标，单位为米，后两列是肤色图采样坐标 | 外部雕刻只写回 XYZ，保持行序、点数和采样坐标之间的对应关系。 |
| [skin.png](../characters/rig/subjects/andy/skin.png) | 480 × 600 的颜色图，透明度表示采样权重。眼球、唇缝和轮廓附近减弱投影 | 若静态牙齿或眼球跟着皮肤移动，检查透明区域和对齐。 |
| [expression.csv](../characters/rig/subjects/andy/expression.csv) | 嘴角外移、上提、唇间开合和眼裂收窄四个毫米值 | 中性表情正确、笑起来不自然时，再调整这里。 |

[Vision 标记提取](../scripts/fit/vision/points.m) 后，[配准代码](../scripts/fit/registration.xgo) 用双眼中点、眼线和 64 mm 参考眼距统一坐标，与[中性点集](../scripts/fit/neutral.csv)拟合平滑位移场。[辅助照片校准](../scripts/fit/views.xgo)分开估计静息脸型和微笑幅度。[网格生成](../scripts/fit/main.xgo)约束眼球、后脑和颈部，用正脸宽度变化估计一部分深度。

参考眼距只用于定标。照片不能提供完整三维深度，强光、透视和原有表情也可能留在肤色图中。先改善照片，再决定是否需要局部雕刻。原始照片不会由应用在运行时加载，生成的肤色图仍含可识别的人脸信息。

## 调整参数

「捏脸」的 18 个滑块分为三页。`MM` 表示毫米。百分比在 JSON 里写成小数，例如界面上的 15% 写作 `0.15`。表中各范围均包含端点。

| 脸型 | 发型 | 细节 |
| --- | --- | --- |
| 颧骨 `cheeksMM`（−8 至 8） | 发长 `hairLengthMM`（0 至 280） | 眉毛 `browDensity`（0 至 1） |
| 下颌 `jawMM`（−10 至 10） | 蓬松度 `hairLiftMM`（0 至 35） | 胡须 `beard`（0 至 1） |
| 鼻梁 `noseMM`（−6 至 6） | 分缝 `hairPartMM`（−25 至 25） | 唇色 `lipTint`（0 至 1） |
| 肤色 `skinTone`（−1 至 1） | 卷度 `wave`（0 至 1） | 微笑 `smile`（0 至 1） |
| 眼角 `eyeTiltMM`（−2 至 2） | 刘海 `fringe`（0 至 1） | 柔光 `softness`（0 至 1） |
| 瞳色 `irisBrown`（0 至 1） | 发色 `hairMelanin`（0 至 1） | 光泽 `gloss`（0 至 1） |

### 配置文件里的精调

| 字段 | 含义 | 取值 |
| --- | --- | --- |
| `skinRGB` | 红、绿、蓝三个底色乘数。先从 `[1, 1, 1]` 开始 | 每项大于 0 且不超过 3 |
| `eyeOffsetMM` | 眼球与眼眶一起移动。`[-2.3, -2.4]` 表示双眼各向内移 2.3 mm、向下移 2.4 mm | 每项 −5 至 5 mm |
| `shape` | 一组局部雕刻参数，应用于所有参考年龄 | 最多 64 项 |

### 局部雕刻示例

[Studio 配置](../docs/examples/studio.json)的 `shape` 数组包含下列一项。它使两侧下颌角在笔刷中心各向内收 4 mm、向上移 1 mm。示例中「下颌」滑块仍为 0，因为该滑块对应的是额外的 `jawMM` 调整。

```json
{
  "region": "jaw angle",
  "centerMM": [48, -58, 48],
  "radiusMM": 37,
  "offsetMM": [-4, 1, 0]
}
```

- `region` 是给人看的标签。`centerMM` 决定笔刷中心，X 为距面部中线的横向距离，Y 向上，Z 朝前，每项范围为 −500 至 500 mm。
- `radiusMM` 决定影响半径，大于 0 且不超过 500 mm。位移向边缘平滑衰减。
- `offsetMM` 决定三个方向的位移，每项范围为 −30 至 30 mm。左右镜像，横向位移在中线归零。需要左右不对称时，可单独编辑 `head.csv` 中的顶点坐标。

## 验收一个角色

![左侧是刘德华角色正面实渲，右侧是拟合参考照片。](../docs/images/andy-comparison.png)

1. **固定条件**　统一年龄、视角和光照。先看中性脸的外轮廓、眼距、鼻尖到嘴唇的距离，再看侧面深度。
2. **检查运动**　从中性调到微笑，观察牙齿和唇缘。等一次眨眼，确认睫毛阴影随眼睑移动。拉动脸颊，检查纹理是否跟随。
3. **检查年龄和材质**　依次看 8、24、58、90 岁。打开手电筒、喷水和吹风，确认毛孔反光、湿润和底色可以分别变化。
4. **检查可复用性**　导出并重新导入配置，在 Web 和 Mac 各切回 Nobody 一次，确认肤色图没有残留。提交新角色时保留 JSON 与上述四个文件，构建缓存由工具生成。

进一步阅读 [编辑器源码](../src/stage/editor.xgo)、[头部装配](../src/cizici/measured.xgo) 和 [GPU 肤色采样](gpu-layout.md)。
