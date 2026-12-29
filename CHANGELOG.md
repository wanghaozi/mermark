# Changelog

本项目遵循 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/) 面向用户的变更记录格式，版本号遵循语义化版本（SemVer）。

## [Unreleased]

## [0.3.1] - 2026-12-29

### Changed

- 取消启动时默认打开示例 Markdown 文档，直接启动应用进入首页，新建文档默认为空白内容。
- 应用图标配色由紫蓝渐变调整为清爽的原生蓝色风格，并同步更新 `.iconset` 与 `.icns` 图标资源。
- 版本号升级至 `0.3.1`（Build `9`）。

### Fixed

- 移除编辑器工具栏与状态栏皮肤入口旁的主题色圆点，避免被误认为未读提示。

## [0.3.0] - 2026-12-29

### Added

- 原生 macOS Markdown 文档编辑、保存和三种视图模式。
- GitHub 风格的 GFM 亮色 / 暗色预览与多套内置皮肤主题。
- 表格、任务列表、自动链接、删除线、脚注和代码高亮。
- Mermaid 离线渲染、单图错误隔离、源码 / SVG 复制和 SVG 导出。
- Mermaid 自动适配、滚轮缩放、拖拽平移、缩放控件、网格开关和当前比例显示。
- Mermaid 大图模式，以及 `+`、`-`、`0` 和方向键操作。
- 文档大纲、相对资源读取、HTML 与 PDF 导出。
- 全局统一的窗口布局偏好（视图模式、侧栏和侧栏页面、窗口位置与尺寸），新窗口和重启后自动恢复。
- 预览页内查找，默认不区分大小写，并支持区分大小写与正则表达式。
- 应用内检查更新：通过 GitHub Releases API 检测新版本，在更新弹窗中直接展示更新内容（Release Notes），支持按芯片架构匹配下载、跳过此版本、24 小时自动检查节流以及在设置中开关。
- 开源与自动化发布支持：新增 `MITNC-1.1` 协议、`THIRD_PARTY_NOTICES.md` 声明（应用设置内可查看）、GitHub Actions CI / Release 工作流与 SHA256 校验文件生成。

### Changed

- 应用 Bundle ID 调整为 `io.github.wanghaozi.mermark`，版本号升级至 `0.3.0`（Build `8`）。
- 菜单栏「帮助」链接调整为指向 GitHub 仓库文档、版本发布记录与 Issues 反馈入口。

### Fixed

- 优化编辑器行列索引、增量预览渲染与分栏滚动性能。
- 修复首次打开 Markdown 文件时 WebView 可能只收到空占位内容，导致预览空白的问题。
- 增加 WebKit 就绪握手、首次渲染重试与 JavaScript 渲染队列串行化。
- 修复 Mermaid 大图在 macOS 13 亮色 / 暗色主题下的兼容问题。
