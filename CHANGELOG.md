# Changelog

本项目遵循面向用户的变更记录格式。当前尚未发布正式版本。

## Unreleased

### Added

- 原生 macOS Markdown 文档编辑、保存和三种视图模式。
- GitHub 风格的 GFM 亮色 / 暗色预览。
- 表格、任务列表、自动链接、删除线、脚注和代码高亮。
- Mermaid 离线渲染、单图错误隔离、源码 / SVG 复制和 SVG 导出。
- Mermaid 自动适配、滚轮缩放、拖拽平移、缩放控件和当前比例显示。
- Mermaid 大图模式，以及 `+`、`-`、`0` 和方向键操作。
- 文档大纲、相对资源读取、HTML 与 PDF 导出。

### Fixed

- 修复首次打开 Markdown 文件时 WebView 可能只收到空占位内容，导致预览空白的问题。
- 增加 WebKit 就绪握手、首次渲染重试与 JavaScript 渲染队列串行化。
- 修复 Mermaid 大图在 macOS 13 亮色 / 暗色主题下的兼容问题。

