# macOS Markdown 编辑器产品设计

> 工作名：Mermark（后续可更名）  
> 产品定位：一款原生、离线优先、以 GitHub 阅读效果为兼容目标的 macOS Markdown 编辑器，并把 Mermaid 作为一等公民。

## 1. 产品目标

Mermark 解决三个核心问题：

1. 写 Markdown 时，预览结果尽可能接近文件上传到 GitHub 后的效果。
2. Mermaid 图表可以即时预览、报错定位、导出和复制，不需要离开编辑器。
3. 保持 macOS 应用应有的速度、键盘操作、文件系统集成和隐私体验。

首个版本不追求 Notion 式块编辑、团队协作或云端同步。它首先是一款可靠的“本地文件编辑器”。

## 2. 目标用户与典型场景

### 目标用户

- 在 GitHub 写 README、Issue 模板和技术文档的开发者
- 使用 Mermaid 维护架构图、时序图、流程图的产品和技术团队
- 希望在本地管理纯文本知识库的 macOS 用户

### 核心场景

- 打开仓库中的 `README.md`，边写边看到接近 GitHub 的最终效果
- 在 ` ```mermaid ` 代码块中编辑图表，实时得到图形和语法错误
- 从 Finder、终端或 Git 仓库中打开多个 Markdown 文件
- 导出 HTML / PDF，或复制 Mermaid 为 SVG / PNG
- 点击预览中的标题、目录、相对链接、图片和任务列表

## 3. 体验原则

### GitHub 兼容优先

“像 GitHub”不是只复制字体和颜色，而是统一以下三层：

- **语法层**：CommonMark + GitHub Flavored Markdown（GFM）
- **行为层**：表格、任务列表、删除线、自动链接、脚注、相对资源、标题锚点
- **视觉层**：采用版本锁定的 `github-markdown-css`，再做极少量应用外壳适配

预览页应展示一个明确的“GitHub 兼容”状态。对 GitHub 不支持、但应用额外支持的能力必须显式标记，不能静默产生不同结果。

### Mermaid 是一等公民

- 代码块变更后 250–400ms 防抖渲染
- 图表保留上一次成功结果，语法错误以行列信息覆盖提示
- 支持放大、缩小、适合窗口、全屏检查
- 支持复制源码、复制 SVG、导出 SVG / PNG
- Mermaid 版本固定，并在偏好设置中显示；升级必须经过兼容性测试

### 原生外壳，Web 预览

编辑与文件管理使用原生能力，预览使用受控的 `WKWebView`。这样既能获得 macOS 的性能和交互，也能复用 GitHub Markdown CSS 与 Mermaid 的标准渲染链路。

## 4. 信息架构

主窗口采用三栏结构：

```text
┌──────────────────────────────────────────────────────────────────┐
│ Toolbar: Sidebar | 文件名 | GitHub Compatible | 视图 | Export   │
├──────────────┬─────────────────────────┬─────────────────────────┤
│ File Sidebar │ Markdown Editor         │ GitHub-style Preview    │
│              │                         │                         │
│ Open Files   │ 行号 / 语法高亮         │ 文档正文                │
│ Outline      │ 当前行高亮              │ Mermaid 图表             │
│ Repo Files   │ Mermaid 代码块辅助      │ 锚点 / 链接 / 图片       │
├──────────────┴─────────────────────────┴─────────────────────────┤
│ Status: UTF-8 | LF | Words | Ln 42, Col 8 | Mermaid: Ready       │
└──────────────────────────────────────────────────────────────────┘
```

### 视图模式

- **编辑**：编辑器占满内容区
- **分栏**：编辑器和预览并排，默认模式
- **预览**：预览占满内容区，适合阅读和演示

窗口宽度不足时，侧栏自动折叠；分栏宽度由用户拖动并按窗口记忆。

### 侧栏

侧栏顶部只保留两个主要切换：

- **Files**：当前目录 / 仓库的 Markdown 与资源文件
- **Outline**：当前文档标题树及 Mermaid 图表列表

第一版不做标签、收藏、数据库等知识库能力。

## 5. 关键交互

### 实时预览与滚动同步

1. 编辑器文本变更后立即更新语法状态。
2. 预览渲染采用 120–180ms 防抖；Mermaid 单独采用更长防抖。
3. 文档解析时给块级节点写入稳定 source map：`data-source-line-start/end`。
4. 滚动同步按“当前可见块 + 块内比例”映射，而不是简单按全文百分比。
5. 点击预览块时，可把编辑器光标定位到对应源码。

### Mermaid 编辑

光标进入 Mermaid 代码块时，编辑器顶部出现轻量上下文工具：

- `Preview diagram`
- `Open focus mode`
- `Copy SVG`
- `Mermaid docs`

语法错误显示在代码块下方，并包含：错误摘要、可能的行号、重新渲染按钮。错误不能导致整个 Markdown 预览失效。

### 链接与资源

- 相对图片和链接以当前 Markdown 文件所在目录解析
- `#anchor` 在预览内滚动
- 相对 `.md` 链接在应用内打开
- `http/https` 链接默认交给系统浏览器
- 本地文件越出当前授权目录时，要求用户通过系统文件选择器授权

### 文件保存

- 使用 macOS document-based app 模型
- 默认自动保存，并提供系统版本历史
- 监听外部文件变更；无本地修改时自动刷新，有冲突时展示双版本差异
- 保持原文件换行风格与编码；新文件默认 UTF-8 + LF

## 6. 渲染兼容方案

### 推荐渲染管线

```mermaid
flowchart LR
    A[Markdown source] --> B[cmark-gfm parser]
    B --> C[AST + source map]
    C --> D[GitHub-compatible HTML]
    D --> E[HTML sanitizer]
    E --> F[WKWebView]
    F --> G[github-markdown-css]
    F --> H[Mermaid renderer]
    H --> I[Accessible SVG]
```

### 具体技术选型

| 层 | 推荐方案 | 原因 |
|---|---|---|
| App Shell | SwiftUI + AppKit bridge | 原生窗口、菜单、快捷键、文档模型 |
| Editor | `NSTextView` + TextKit 2 | 大文档性能、输入法、原生文本能力 |
| Markdown | `cmark-gfm` | GitHub 官方维护的 GFM 参考实现 |
| Preview | `WKWebView` | CSS / SVG / Mermaid 兼容成熟 |
| Visual style | 锁定版本的 `github-markdown-css` | 接近 GitHub 的正文视觉 |
| Mermaid | 锁定版本、离线内置的 Mermaid ESM bundle | 无网络依赖、版本可控 |
| Code highlight | Tree-sitter（编辑器）+ GitHub 风格高亮 CSS（预览） | 增量解析和一致视觉 |
| Sanitization | 原生 allowlist + DOMPurify（预览二次防护） | 防止文档注入脚本 |
| Tests | XCTest + Playwright/WebKit 快照 | 同时验证原生行为与渲染差异 |

### “与 GitHub 一样”的边界

无法承诺像素级永久一致，因为 GitHub 会更新 CSS、HTML 结构、语法扩展和 Mermaid 版本。产品应采用“兼容基线版本”策略：

- 在 About / Settings 显示：GFM、CSS、Mermaid 的具体版本
- 用固定 fixture 仓库覆盖 GitHub 常见语法
- 每次升级渲染依赖前，生成 GitHub 页面与本地预览的视觉差异报告
- 对 GitHub 未公开或服务端专属行为，保持可预测而不是猜测

## 7. 安全模型

Markdown 文件属于不可信输入。默认策略：

- 禁止文档内脚本、iframe、对象嵌入和事件处理属性
- Mermaid 使用严格安全级别，不允许任意 HTML 标签注入
- `WKWebView` 使用非持久数据存储，阻止任意导航与网络请求
- 本地资源通过自定义 URL scheme 和授权目录白名单读取
- 导出 HTML 时默认内联安全 CSS / SVG，不携带运行脚本
- 打开外部链接前遵循用户偏好，可选显示目标域名确认

## 8. macOS 菜单与快捷键

| 操作 | 快捷键 |
|---|---|
| 新建 / 打开 / 保存 | `⌘N` / `⌘O` / `⌘S` |
| 快速打开文件 | `⌘P` |
| 查找 / 替换 | `⌘F` / `⌥⌘F` |
| 编辑 / 分栏 / 预览 | `⌘1` / `⌘2` / `⌘3` |
| 显示侧栏 | `⌥⌘S` |
| Mermaid 聚焦模式 | `⌥⌘M` |
| 插入链接 / 图片 | `⌘K` / `⇧⌘K` |
| 导出 | `⇧⌘E` |

文本格式快捷键（粗体、斜体、代码、标题、列表）应操作 Markdown 标记，而不是引入富文本状态。

## 9. 首版范围

### MVP 必须有

- 打开、新建、编辑、自动保存 Markdown 文件
- CommonMark + GFM 预览
- GitHub 风格亮色 / 暗色正文
- Mermaid 实时渲染与错误提示
- 编辑 / 分栏 / 预览三种模式
- 目录、相对链接、相对图片、标题锚点
- 查找替换、行号、基础 Markdown 语法高亮
- HTML / PDF 导出，Mermaid SVG / PNG 导出
- macOS 菜单、快捷键、最近文件、拖放打开

### 第二阶段

- 文件夹 / Git 仓库工作区
- 多标签页、全局搜索、文档大纲拖动
- 拼写检查、格式化、Markdown lint
- 粘贴图片并自动保存到指定 assets 目录
- Git diff 预览、Source Control 状态提示

### 暂不进入

- 云同步、账号系统、多人协作
- 所见即所得块编辑器
- 插件市场
- AI 写作功能
- 非 Markdown 知识库数据库

## 10. 推荐工程结构

```text
Mermark/
├── App/
│   ├── MermarkApp.swift
│   ├── Commands/
│   └── Settings/
├── Document/
│   ├── MarkdownDocument.swift
│   ├── FileAccessCoordinator.swift
│   └── ExternalChangeMonitor.swift
├── Editor/
│   ├── MarkdownTextView.swift
│   ├── SyntaxHighlighter.swift
│   └── ScrollSyncController.swift
├── Preview/
│   ├── PreviewWebView.swift
│   ├── PreviewBridge.swift
│   ├── Sanitizer.swift
│   └── Resources/
│       ├── github-markdown.css
│       ├── mermaid.esm.min.mjs
│       └── preview.js
├── Rendering/
│   ├── GFMRenderer.swift
│   ├── SourceMap.swift
│   └── MermaidBlock.swift
├── Export/
├── Tests/
│   ├── Fixtures/
│   ├── RenderingTests/
│   └── SnapshotTests/
└── Vendor/
    └── cmark-gfm/
```

模块边界的关键点是：编辑器不直接拼 HTML，渲染器不负责窗口状态，WebView 不直接访问任意文件系统。

## 11. 验收标准

首版发布前至少满足：

- 10MB / 10 万行 Markdown 文件仍可输入，不阻塞主线程
- 普通文档预览更新 P95 小于 200ms，单个常规 Mermaid 图 P95 小于 500ms
- 断网时所有编辑、预览、Mermaid 和导出功能可用
- GitHub fixture 中的 GFM 结构测试全部通过
- 亮色、暗色下的核心 fixture 快照无非预期差异
- 中文输入法组合文本不会触发错误保存或光标跳动
- 恶意 HTML / Mermaid fixture 无脚本执行、无越权文件读取、无未授权网络请求

## 12. 交付节奏建议

### Sprint 1：可用骨架（1–2 周）

Document app、原生编辑器、WKWebView、基础 GFM 预览、亮暗主题。

### Sprint 2：Mermaid 与兼容（1–2 周）

Mermaid 渲染、错误隔离、source map、相对资源、GitHub fixture。

### Sprint 3：产品化（1–2 周）

大纲、三种视图、滚动同步、导出、偏好设置、性能与安全测试。

### Sprint 4：发布（约 1 周）

沙盒权限、签名、公证、自动更新方案、帮助文档、崩溃与隐私策略。

## 13. 最关键的产品决策

建议把首版定义为“GitHub-compatible Markdown document editor”，而不是通用笔记软件。这个约束会让技术选型、界面和测试标准都更清晰，也能形成有辨识度的卖点：**本地写，GitHub 上看到的基本就是现在看到的。**
