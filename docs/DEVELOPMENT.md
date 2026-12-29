# Mermark 开发指南

## 环境

- macOS 13 或更新版本
- Apple Swift 6
- Command Line Tools，或已选择的完整 Xcode 工具链
- Node.js（用于检查内置预览 JavaScript）

项目使用 Swift Package Manager，不依赖 Xcode 工程文件。

## 常用命令

```bash
# Swift Release 构建并打包 .app
./scripts/build-app.sh

# 构建并启动应用
./scripts/run-app.sh

# 执行提交前的完整检查
./scripts/check.sh
```

`scripts/check.sh` 会执行：

1. `preview.js` JavaScript 语法检查。
2. `Info.plist` 格式检查。
3. Markdown 大纲解析 fixture 检查。
4. 窗口布局偏好的默认值、写回和恢复检查。
5. Swift Release 构建与 `.app` 打包。
6. 应用签名完整性验证。

## 架构概览

```mermaid
flowchart LR
    A[MarkdownDocument] --> B[MarkdownEditorView]
    A --> C[PreviewWebView]
    C --> D[markdown-it]
    D --> E[DOMPurify]
    E --> F[GitHub Markdown CSS]
    E --> G[Mermaid]
    G --> H[Interactive SVG]
    C <--> I[WKScriptMessageHandler]
```

主要模块：

- `App/`：应用入口、设置和资源解析。
- `Document/`：SwiftUI `FileDocument` 与 Markdown 文件读写。
- `Editor/`：AppKit 编辑器桥接和语法高亮。
- `Preview/`：`WKWebView` 生命周期、脚本消息和导出控制。
- `Resources/`：HTML / CSS / JavaScript 渲染层及锁定版本的第三方资源。
- `UI/`：主窗口、侧栏、状态栏与视图模式。

## 预览生命周期

1. SwiftUI 创建 `PreviewWebView`。
2. `preview.html` 加载内置 Markdown、清洗、代码高亮和 Mermaid 运行时。
3. JavaScript 通过 `previewReady` 通知 Swift。
4. Swift 发送最新 Markdown 和基准目录。
5. JavaScript 串行渲染 Markdown，并为每个 Mermaid 代码块创建独立图表卡片。
6. `previewRendered` 返回渲染完成状态；错误通过 `previewError` 记录。

`FileDocument` 打开文件时可能先发布空占位内容。`EditorWindow` 在占位内容变为真实内容时重新创建一次 WebView，避免首次打开文件出现空白预览。

## Swift / JavaScript 消息

JavaScript 发往 Swift 的主要 action：

- `previewReady`
- `previewRendered`
- `previewError`
- `openLink`
- `copyText`
- `saveSVG`

增加 action 时，需要同时更新 `preview.js` 和 `PreviewWebView.Coordinator`，并验证消息体经过类型检查。

分栏模式通过 `mermarkSetScrollSync(enabled)` 开关网页端滚动同步。源码行和页面坐标的索引在正文、图片、图表、字体或窗口尺寸变化时失效。滚动时合并同一帧的更新，并通过 `previewScrolled` 回传行号、行内比例、修订号和页面标识。由编辑器发起的定位不回传。

`PreviewRenderQueue` 为每次文稿变更分配递增修订号。原生端先通知 `mermarkExpectRevision(revision, pageID)`，再在防抖结束时调用 `mermarkRender({markdown, baseDirectory, revision, pageID})`。页面通过 `previewRendered` 或 `previewError` 回传相同的修订号和页面标识。页面重新加载会分配新的标识。HTML 和 PDF 导出会提交待处理的最新修订，并等待对应回执。

Markdown 仍按全文解析和清洗。普通文稿比较清洗后的顶层块，复用源码范围及内容都一致的节点。表格和列表作为完整的顶层块比较。带图表、脚注、引用定义或重复标题的文稿重新应用完整的清洗结果。

有图文稿首次渲染时才加载本地 Mermaid 脚本。图表按源码、主题和渲染配置复用，每个实例保留自己的 SVG、工具按钮和缩放状态。原生端把图表距离本次编辑满 300 ms 的剩余时间随正文送入页面。页面在正文更新后只等待这段剩余时间，再渲染需要更新的图。

单图错误通过 `previewRendered.diagramError` 回传，同时在预览里标出错误和旧图状态。HTML、PDF 导出会报告错误，对应图的 SVG 按钮暂时停用。主题变化可以用同一修订号触发重绘，`previewRendering` 会取消这个修订此前的导出就绪状态。

## 修改渲染依赖

第三方运行时位于 `Sources/Mermark/Resources/vendor/`。升级时应：

1. 记录准确版本和上游来源。
2. 保留相应许可证和版权信息。
3. 运行现有 fixture。
4. 验证亮色 / 暗色主题。
5. 验证大图缩放、拖拽、键盘操作、复制和导出。
6. 使用大型 Mermaid 文档进行冷启动测试。

## 提交前检查

```bash
./scripts/check.sh
git status --short
```

不要提交以下构建产物：

- `.build/`
- `build/`
- `DerivedData/`
- `.DS_Store`

## 分发说明

`build-app.sh` 默认执行 ad-hoc 签名并生成 `arm64`、`x86_64`、`universal` 三个 `.zip` 包以及 `SHA256SUMS.txt`。可通过环境变量 `MERMARK_EXPECT_VERSION` 校验 `App/Info.plist` 中的版本号与发布 Tag 是否一致。

单人通过 GitHub 发版的标准流程：

1. 更新 `CHANGELOG.md`，将改动整理到 `## [X.Y.Z] - YYYY-MM-DD`。
2. 更新 `App/Info.plist` 中的 `CFBundleShortVersionString`（如 `0.3.0`）和 `CFBundleVersion`（递增整数）。
3. 本地运行 `./scripts/check.sh` 确认所有检查、构建与签名验证通过。
4. 提交变更并推送 Tag：

   ```bash
   git tag vX.Y.Z
   git push origin main vX.Y.Z
   ```

5. `.github/workflows/release.yml` 会自动运行校验、打包三架构应用、从 `CHANGELOG.md` 提取更新说明并附带 Gatekeeper 提示，随后发布 GitHub Release 并上传压缩包与 `SHA256SUMS.txt`。

若未来配置 Apple Developer ID 证书与公证，可在 `release.yml` 中接入证书导入、`codesign` hardened runtime 与 `notarytool` 流程。
