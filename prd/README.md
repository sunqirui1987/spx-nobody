# SPX Nobody 产品与技术文档

[返回项目首页](../README.md) · [快速启动](../README.md#快速启动) · [常见问题](testing.md#常见问题)

## 使用与设计

| 任务 | 文档 |
| --- | --- |
| 了解支持的平台、功能边界和交付要求 | [产品范围](product.md) · [验收标准 R1–R12](product.md#验收标准) |
| 启动指定角色、控制镜头或调整画质 | [操作与参数](interaction.md) · [Web 查询参数](interaction.md#web-查询参数) |
| 保存造型或从照片创建新人物 | [角色制作指南](characters.md) · [可拖入的 JSON 示例](../docs/examples/studio.json) · [参数表](characters.md#调整参数) |

## 开发与维护

| 任务 | 文档 |
| --- | --- |
| 配置工具链、构建应用、发布站点 | [构建与发布](build.md) · [GitHub Pages](build.md#发布-web-版) |
| 修改共享控件、事件处理或平台入口 | [架构与源码导航](architecture.md) · [按功能查源码](architecture.md#修改入口) |
| 了解头部装配、年龄形态和材质来源 | [人像模型与数据](model.md) · [源数据与构建缓存](model.md#源数据与构建缓存) |
| 调试软组织、毛发、喷水或帧率 | [渲染、物理与性能](rendering.md) · [动态分辨率](rendering.md#动态分辨率) |
| 调整着色器参数、纹理或缓冲区 | [GPU 数据布局](gpu-layout.md) · [资源绑定表](gpu-layout.md#group-0-资源绑定) |
| 复现问题、检查两端差异 | [测试与故障排查](testing.md) · [两端手动验收](testing.md#两端手动验收) · [读取 Metal 画面](testing.md#读取-metal-回归画面) |

## 从一个问题开始

- **同一角色在两端看起来不同**　先核对[年龄和镜头](interaction.md#指定启动角色)。若轮廓一致、肤色不同，检查[肤色图采样](gpu-layout.md#顶点与纹理坐标)及窗口缩放后的资源绑定。
- **正脸接近照片，笑起来却不自然**　先区分[静息网格和表情数据](characters.md#四个生成文件)，再按[角色验收步骤](characters.md#验收一个角色)检查眼睑、牙齿和唇缘。
- **新增控件只在一个平台有效**　先看 [SPX 的事件处理](architecture.md#spx-负责什么)，再核对[平台运行循环](architecture.md#平台运行循环)中的输入映射。

项目配置见 [Makefile](../Makefile)、[go.mod](../go.mod) 和 [Pages 工作流](../.github/workflows/pages.yml)。来源与许可见 [NOTICE](../NOTICE)。
