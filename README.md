# Mermark

Mermark 是一款原生、离线优先的 macOS Markdown 编辑器，以 GitHub 的 Markdown 阅读效果为兼容目标，并为 Mermaid 大图提供缩放、平移和聚焦查看能力。

## 功能

- 原生 macOS document-based 应用，可新建、打开和保存 Markdown 文件
- 编辑、分栏、预览三种视图，以及文档大纲、标题跳转和状态栏
- 分栏模式下编辑器与预览双向同步滚动
- 编辑和分栏视图的窗口工具栏提供自动换行开关，并记住上次选择
- 跨文档统一并持久化的窗口布局偏好，新窗口和重启后均应用同一布局
- 基于 AppKit `NSTextView` 的编辑器，支持查找、撤销和 Markdown 语法高亮
- 中文输入法组合输入不会被预览刷新或语法高亮打断
- 预览页内查找，默认不区分大小写，支持区分大小写和正则表达式
- GitHub 风格的亮色 / 暗色预览
- 表格、删除线、自动链接、任务列表、脚注和代码高亮
- Mermaid 离线渲染和单图错误隔离
- Mermaid 自动适配、滚轮缩放、鼠标拖拽、键盘平移及大图模式
- Mermaid 源码 / SVG 复制和 SVG 导出
- 受控的本地相对图片读取与 HTML 清洗
- 自包含 HTML 和 PDF 导出
- 内置版本检查更新：基于 GitHub Releases API 检测新版本、展示更新内容并匹配架构下载（可在设置中关闭）

## 下载与安装

前往 [GitHub Releases](https://github.com/wanghaozi/mermark/releases/latest) 下载对应架构的压缩包：

- **Apple Silicon（M1 / M2 / M3 / M4）**：`Mermark-<version>-macos-arm64.zip`
- **Intel Mac**：`Mermark-<version>-macos-x86_64.zip`
- **通用版（Universal）**：`Mermark-<version>-macos-universal.zip`

解压后将 `Mermark.app` 拖入 `/Applications`。发布包附带 `SHA256SUMS.txt` 可用于校验文件完整性。

> **首次打开提示**：当前发布包使用 **ad-hoc 签名**（暂未经过 Apple Developer ID 签名与公证）。如果系统提示“无法验证开发者”或“应用已损坏”，请在终端执行以下命令放行：
>
> ```bash
> xattr -dr com.apple.quarantine /Applications/Mermark.app
> ```
>
> 或前往「系统设置 → 隐私与安全性」点击「仍要打开」。

## 系统要求

- macOS 13 Ventura 或更新版本
- Apple Swift 6 与 Command Line Tools
- 构建源码不要求安装完整 Xcode

## 快速开始

构建 Release 应用：

```bash
./scripts/build-app.sh
```

构建会同时生成三种架构的压缩包，解压后统一为 `Mermark.app`，构建架构信息保留在应用包 `Info.plist` 及「关于 Mermark / 设置 → 软件更新 / 检查更新」界面中：

- `build/Mermark-<version>-macos-arm64.zip`（内含 `Mermark.app`，Apple Silicon）
- `build/Mermark-<version>-macos-x86_64.zip`（内含 `Mermark.app`，Intel）
- `build/Mermark-<version>-macos-universal.zip`（内含 `Mermark.app`，Universal）

其中 `build/Mermark.app` 为本地 Universal 版本，方便现有脚本兼容。构建并直接启动：

```bash
./scripts/run-app.sh
```

直接启动应用会进入首页。从 Finder 双击 Markdown 文件会直接打开文档，点击工具栏的首页按钮可回到首页。在首页，可以从“最近打开”继续编辑，也可以点击“打开文件夹”浏览项目中的 Markdown 文件，或使用“打开文件”直接选择 `.md` / `.markdown` 文件。默认分栏模式会同时显示编辑器和 GitHub 风格预览。

> 当前构建使用本机 ad-hoc 签名，适合本地开发和测试。分发给其他用户前需要配置正式的 Developer ID 签名与公证。

## Mermaid 示例

````markdown
```mermaid
sequenceDiagram
    participant User
    participant Mermark
    participant Preview
    User->>Mermark: 编辑 Markdown
    Mermark->>Preview: 安全渲染
    Preview-->>User: GitHub 风格文档 + Mermaid
```
````

渲染完成后可直接进行以下操作：

| 操作 | 鼠标 / 键盘 |
|---|---|
| 缩放 | 滚轮、工具栏 `+` / `-`、键盘 `+` / `-` |
| 平移 | 按住鼠标拖拽、方向键 |
| 恢复适配 | “重置视图”或键盘 `0` |
| 聚焦查看 | “放大查看”打开覆盖当前文档窗口的大图浮层 |
| 复用图表 | 复制 Mermaid 源码、复制 SVG 或导出 SVG |

## 验证

运行完整检查，包括 JavaScript 语法、应用元数据、Markdown 大纲解析、窗口布局持久化、Release 构建和签名验证：

```bash
./scripts/check.sh
```

## 文档

- [用户指南](docs/USER_GUIDE.md)
- [开发指南](docs/DEVELOPMENT.md)
- [产品与技术设计](PRODUCT_DESIGN.md)
- [变更记录](CHANGELOG.md)

## 项目结构

```text
App/                    应用元数据与图标
Sources/Mermark/        Swift 源码与内置 Web 预览资源
Tests/                  解析器检查与 Markdown fixture
docs/                   用户与开发文档
scripts/                构建、运行与检查脚本
```

## GitHub 兼容边界

Mermark 锁定前端依赖版本，以提供稳定、离线、接近 GitHub 的效果。GitHub 会持续更新服务端解析逻辑和样式，因此不能保证永久像素级一致；GitHub 专属的服务端扩展也可能与本地预览不同。

## 第三方组件

运行时前端组件均打包在应用内部：

- Mermaid 11.17.0
- markdown-it 14.1.0
- markdown-it-footnote 4.0.0
- DOMPurify 3.4.14
- highlight.js 11.12.0
- github-markdown-css 5.9.0

以上组件使用各自的开源许可证，完整说明与许可证文本见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)，也可在应用「设置 → 兼容组件 → 开源许可与第三方声明」中查看。

## 许可

本项目自身源码与原创资源采用 **MIT + No Capture License (MITNC-1.1)**（SPDX: `LicenseRef-MITNC-1.1`），属于 **Source-Available 许可**（非 OSI 认证的传统开源协议）。完整条款见 [LICENSE](LICENSE)。

`Sources/Mermark/Resources/vendor/` 下打包的第三方前端组件不受 `MITNC-1.1` 影响，继续沿用其各自原有的开源许可证，详见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
