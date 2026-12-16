# Mermark macOS 性能优化实施计划

> 面向执行代理，实施时选用 `superpowers:subagent-driven-development` 或 `superpowers:executing-plans`，按任务逐项执行并用 `- [ ]` 跟踪进度。

**目标**　让长文档的输入、光标移动和分栏滚动保持流畅，缩短预览等待时间，并防止恢复多个窗口时再次卡住。

**架构**　保留 SwiftUI、AppKit 和 WKWebView。每个文档维护独立的行索引和修订号，后台计算大纲、高亮范围，主线程只应用当前版本需要的变化。先优化 Swift 和预览逻辑，最后用端到端数据决定是否试验 Rust 模块。

**技术栈**　macOS 13+、Swift 6、NSTextView、WebKit、markdown-it、DOMPurify、Mermaid、Node.js。

**设计依据**　[产品设计第 3、5、7、11 节](../PRODUCT_DESIGN.md) · [开发指南](../docs/DEVELOPMENT.md) · [当前功能与构建说明](../README.md)

**计划日期**　2026-12-15　　**基线版本**　0.2.5（7）　　**状态**　第一阶段已在本地分支实现，尚未发布。[第一阶段实测](mermark-performance-phase1-results.md) · [第二阶段实测](mermark-performance-phase2-results.md)。第二阶段任务 4–6 已实现，任务 7 已完成[首轮可见窗口复测](mermark-performance-results.md)。

## 实施顺序

| 阶段 | 优先完成的工作 | 何时进入下一步 |
|---|---|---|
| 准备 · 任务 0 | 固定测试样本、记录基线和主线程耗时 | 相同输入可复测，能区分编辑、预览和图表耗时 |
| 第一阶段 · 任务 1–3 | 行索引、统计缓存、局部高亮、窗口恢复 | 先交付可独立验证的原生编辑器优化，复测输入和大文档 |
| 第二阶段 · 任务 4–6 | 分栏滚动、预览调度、局部更新、Mermaid 复用 | 预览和图表满足时延目标，并通过内容一致性与导出检查 |
| 第三阶段 · 任务 7 | 复测并决定是否引入 Rust | 达标就保留 Swift。仅对仍占主要耗时的纯计算模块做对照实验 |

## 1. 性能基线与判断

0.2.4 在恢复文档窗口时，主线程 **436 次采样全部停在语法高亮的正则匹配中**。旧规则在遇到长度不同的反引号串时可能反复匹配空字符串。0.2.5 修复后，原来的 4 个文档窗口均成功恢复，静置时两次 CPU 读数均为 0.0%。这次故障有明确的触发条件，后续要保留[现有回归测试](../Tests/SyntaxHighlighterCheck/main.swift)。

### 本机微基准

在 Apple Silicon、macOS 27.2.1 上使用 Swift 优化编译，生成中英文段落、标题、列表、链接和代码块混排的 LF 文档。用独立 NSTextView 更改文末一个字符后执行高亮，另行测量大纲解析和文末行列计算。预热一轮，取 9 轮中位数。

| 合成样本 | 修改一字并全文高亮 | 大纲解析一次 | 当前文末行列计算 | Swift 索引查询原型 |
|---|---:|---:|---:|---:|
| 50,589 字节 · 652 行 | 3.91 ms | 0.72 ms | 4.47 ms | 0.007 ms |
| 255,213 字节 · 3,298 行 | 7.59 ms | 3.65 ms | 23.38 ms | 0.015 ms |
| 1,047,725 字节 · 13,546 行 | 33.65 ms | 15.93 ms | 94.82 ms | 0.007 ms |

最先改行列计算。当前实现每次截取从文首到光标的全部文本并拆行，文件越长、光标越靠后，代价越高。原型预先记录行首，查找时只计算当前行的列数。表中索引查询不含建表、维护、布局或绘制成本，各列不能相加推算一次按键的延迟。

在最大样本上，两种语言扫描同一份预先准备的 UTF-16 缓冲区，将 LF 后的位置写入预分配数组，得到完全相同的索引。每轮 20 次，取 11 轮中位数，**Swift 约 0.219 ms，Rust 约 0.208 ms**。这约 0.01 ms 的差距不足以支持重写编辑器。此实验只覆盖建表，未比较完整解析器和应用的端到端性能。

## 2. 目标与验收口径

[产品设计第 11 节](../PRODUCT_DESIGN.md)已有明确目标。下表将其与本轮建议分开。测试规模、计时边界和统计方法为本计划建议。任务 0 已建立离屏基线，屏幕显示延迟另行测量。

| 来源 | 场景 | 目标与测量方式 |
|---|---|---|
| 产品设计 | 大文档 | 分别测试 10 MB、10 万行及两者同时满足的样本。在首、中、尾输入、粘贴、撤销，核对全文与光标，记录主线程最长阻塞 |
| 产品设计 | 普通预览 | P95 < 200 ms。约 50 KB 无图文档，从最后一次提交编辑至对应版本正文完成布局并进入下一绘制帧，含防抖 |
| 产品设计 | 一张常规 Mermaid 图 | P95 < 500 ms。以 [open-test.md](../Tests/Fixtures/open-test.md) 为样本，从修改图源码至新 SVG 在预览中可见，含防抖。首次加载单列 |
| 本轮建议 | 启动与打开 | 无恢复窗口时，进程启动至首页可操作 < 1 s。已启动后打开约 1 MB 文档至可编辑 < 500 ms。四窗口恢复另测 |
| 本轮建议 | 输入与光标 | 约 1 MB 文档，行列查询 P95 < 1 ms，单次编辑事件的主线程同步工作 P95 < 5 ms。另报按键到显示的延迟 |
| 本轮建议 | 分栏滚动 | 60 Hz 屏幕目标 60 FPS。双向各滚动 30 s，记录帧间隔 P95、超过 33.3 ms 的帧数及定位偏差 |
| 本轮建议 | 空闲与内存 | 约 50 KB 单窗口编辑模式，稳定 30 s 后采样 60 s，应用平均 CPU < 1%，主进程物理内存占用 < 100 MB。分栏另列 WebKit 占用 |

**复测方法**　同一台 Mac、相同 Release 构建参数、窗口尺寸、字号、视图模式和电源状态。交互预热 5 次后测 100 次，升序第 95 项为 P95。启动和打开各做 10 次独立试验，报告中位数与最慢一次。超时单独计数，不剔除慢样本。对比时保存版本、工具链、样本校验值和原始结果。主线程预算参考 [Apple 应用响应性能指南](https://developer.apple.com/documentation/xcode/improving-app-responsiveness)。

## 3. 全局约束

- 保持原生文档模型、离线资源和编辑、分栏、预览三种模式。保留查找、撤销、自动保存、相对资源、HTML/PDF 导出和 SVG 复制与导出。
- AppKit 视图、选区和文本属性只在主线程访问。后台只读不可变快照，结果带文档身份和修订号。组合输入期间不覆盖标记文本，不把未确认文字提交到预览或保存链路。
- 保留非持久化 WebKit、授权目录检查、DOMPurify 清洗、Mermaid 严格模式和脚本限制。缓存命中与完整渲染遵循同一安全规则。
- 仅用合成样本做自动化测试，不依赖真实用户文稿。计时日志只记录版本、大小、耗时和计数。构建产物及原始日志保存在 `.build/`，不纳入提交。
- 性能预算和功能正确性分别验收。现有 `./scripts/check.sh` 检查构建、签名及部分功能，无法证明交互 P95 已达标。

## 4. 重点复核的五种情况

| 条件 | 用户应看到的结果 | 负责的任务 |
|---|---|---|
| 中文组字、表情、组合字符和 CRLF 混排 | 光标行列正确，输入法候选不消失，撤销后正文一致 | 1、3 |
| 文稿没变，只移动光标、悬停大纲或切换窗口 | 大纲与统计沿用当前文稿的结果，窗口之间不串数据 | 2 |
| 恢复多窗口，其中一篇含未闭合反引号或超长代码块 | 所有窗口都能响应，过期任务不能覆盖新内容 | 3 |
| 分栏滚动时图片加载、窗口缩放或切回纯预览 | 两侧定位不来回跳，纯预览停止发送滚动同步消息 | 4 |
| 快速撤销、重复图表、修改后立即导出 | 预览和导出对应最新正文，图表之间不串状态，单图错误不影响其他图 | 5、6 |

---

## 5. 实施任务

以下路径均相对仓库根目录。标为“新增”的文件是计划产物。每项先写能失败的检查，再接入实现。新增功能测试沿用 `Tests/<名称>/main.swift` 的独立可执行文件形式，注册到 `scripts/check.sh`。各项通过后分别提交，只纳入该项的变更。

### 任务 0 · 建立可重复的基准

**文件**　新增 `Tests/PerformanceCheck/main.swift`、`Tests/PerformanceCheck/Fixtures.swift`、`scripts/benchmark.sh`。标记计时边界时涉及 `Sources/Mermark/Editor/MarkdownEditorView.swift`、`Sources/Mermark/Preview/PreviewWebView.swift` 和 `Sources/Mermark/Resources/preview.js`。

**接口**　脚本提供 `./scripts/benchmark.sh --suite editor`、`--suite preview` 与 `--suite all`。各套件向 `.build/performance/` 写入按版本和时间区分的 JSON 报告。报告区分微基准和真实窗口测量。

- [x] 写 `testReportCoverage`，断言缺少样本字节数、构建版本、操作名、有效样本数、超时数或原始耗时数组时拒绝报告。用一份缺失耗时的报告确认测试失败。
- [x] 固定样本生成器。每节含一个二级标题、六段中英文正文、两个列表项、一处链接和一个 Swift 围栏。生成约 50 KB、250 KB、1 MB 三档，另加 10 MB、10 万行、超长单行及 0、1、20 张图的样本。
- [x] 用优化构建分别计时编辑操作与原生高亮、统计、预览提交、正文与图表的离屏布局。由原生侧以同一单调时钟计算起止时间，按修订号关联 WebKit 回执。每个超时样本保留失败状态。
- [ ] 单独补测正文和图表在真实窗口的绘制帧与生产防抖，列入第二阶段验收。
- [x] 执行 `./scripts/benchmark.sh --suite all`，检查两次运行的样本校验值一致、各档结果齐全。未接入的测量显示“未测”，不得填零。保存改动前的基线。
- [x] 单独提交基准工具与样本生成器，提交说明建议为 `test: add repeatable editor and preview benchmarks`。

### 任务 1 · 让行列定位和跳转共用行索引

**文件**　新增 `Sources/Mermark/Model/LineIndex.swift`、`Tests/LineIndexCheck/main.swift`。修改 [MarkdownEditorView.swift](../Sources/Mermark/Editor/MarkdownEditorView.swift) 的 `updateCursor()`、按行跳转和双向滚动定位。

**接口**　`LineIndex.init(_ text: NSString)`、`position(atUTF16 offset: Int, in text: NSString) -> CursorPosition`、`start(ofLine line: Int) -> Int`、`mutating func replace(_ oldRange: NSRange, with replacement: String, in updatedText: NSString)`。行列从 1 开始，偏移从 0 开始。

- [x] 写 `testUnicodeAndNewlines` 与 `testEditsMatchFullRebuild`。输入 `甲🙂\r\n乙\n`，断言行首为 `[0, 5, 7]`，偏移 3 为第 1 行第 3 列。覆盖插入换行、删除 CRLF 的一半、尾部空行、组合字符、粘贴和撤销。
- [x] 将检查接入 `./scripts/check.sh`，确认旧版缺少该接口或用例失败。记录旧版文末查询基线。
- [x] 初始化时记录 UTF-16 行首，查询用二分，列数只计算当前行到光标的字素簇。替换时重扫改动及相邻换行边界，修正后续偏移。全文替换或无法确认变更范围时重建。索引更新要早于对应选区查询。
- [x] 运行 `./scripts/check.sh` 和 `./scripts/benchmark.sh --suite editor`。逐次编辑结果须等于独立全量重建，约 1 MB 样本行列查询 P95 < 1 ms。单列文首插入与超长单行耗时，防止把查询成本转移给编辑。
- [x] 单独提交行索引、编辑器接入和测试，建议 `perf: index line starts for cursor and navigation`。

### 任务 2 · 大纲和字数按文档修订号缓存

**文件**　新增 `Sources/Mermark/Model/DocumentAnalysis.swift`、`Tests/DocumentAnalysisCheck/main.swift`。修改 [EditorWindow.swift](../Sources/Mermark/UI/EditorWindow.swift)，复用 [EditorModels.swift](../Sources/Mermark/Model/EditorModels.swift) 中的 `MarkdownOutlineParser`。

**接口**　每个文档持有 `DocumentAnalysis`，以 `submit(text: String, revision: UInt64)` 提交已确认文本，以 `snapshot` 提供同一修订号的 `headings: [OutlineItem]`、`characterCount: Int` 和 `wordCount: Int`。修订号按文档递增，后续高亮和预览共用。

- [x] 写 `testAnalysisReuse`，同一版本请求 100 次只解析一次。写 `testLateResult`，两个窗口使用相同修订号，互不覆盖。旧任务晚到时仍显示新版本标题。
- [x] 运行 `./scripts/check.sh`，确认缓存检查在现有逐次计算的实现上不通过。
- [x] 在首次载入及正文确认变更时更新修订号，外部替换和撤销也要更新。后台按最新快照计算，主线程只发布匹配结果。侧栏、状态栏共用快照，光标、悬停、滚动及换肤均不触发计算。
- [x] 运行 `./scripts/check.sh`。验证两份文稿的修订号互相隔离，重复请求 100 次只解析一次，移动光标 100 次后修订号不变。
- [x] 在两个离屏 NSWindow 间交替移动光标 100 次，复核解析次数。修改标题所在行后，通过大纲行号调用编辑器跳转并核对定位。
- [x] 单独提交文档分析与测试，建议 `perf: reuse outline and counts by document revision`。

### 任务 3 · 增量高亮与窗口恢复

**文件**　修改 [MarkdownSyntaxHighlighter.swift](../Sources/Mermark/Editor/MarkdownSyntaxHighlighter.swift)、`Sources/Mermark/Editor/MarkdownEditorView.swift`、`Tests/SyntaxHighlighterCheck/main.swift`。新增 `Sources/Mermark/Editor/HighlightScanner.swift`。

**接口**　`HighlightScanner.scan(text: String, dirtyRange: NSRange, revision: UInt64) -> HighlightPatch`。结果包含修订号、需要重置的 UTF-16 范围、标记类型与区间。后台侧不持有 NSTextView、字体或颜色。窗口关闭时取消任务。

- [x] 在既有反引号用例上增加 `testPatchMatchesFullScan`、`testIgnoreStalePatch`、`testMarkedTextUnchanged`。插入或删除围栏后，局部结果须与全量扫描一致，旧版本和组字中的补丁均不写入。
- [x] 执行 `./scripts/check.sh`，确认新检查能捕获全文重设或旧补丁覆盖。保留已有 5 秒超时保护。
- [x] 复用已编译的规则，先处理可视区和变化行，跨行语法向前定位到可靠边界，向后扫描到解析状态与旧结果重新一致。边界不确定时允许后台全量重算。合并待处理范围，丢弃过期结果。
- [x] 首次打开先显示可编辑文本，主线程分批应用必要的样式差异，保留选区、撤销和滚动位置。提交前再次检查文档身份、修订号及 `hasMarkedText()`。中文输入确认后再调度。
- [x] 执行 `./scripts/check.sh` 和编辑基准。在独立测试配置中恢复 4 个窗口，分别放入普通文档、未闭合反引号、含嵌套反引号的代码块、10 MB 长文档。验证都可输入，记录首个可编辑窗口及全部就绪时间，关闭窗口后无回写。
- [x] 单独提交增量高亮和恢复测试，建议 `perf: apply revision-safe highlighting patches`。

**第一阶段验收**　复测第 2 节的启动、打开、输入、行列、空闲和大文档指标。若长文档仍卡顿，单独测量全文字符串转换、SwiftUI 绑定和文本布局后再决定是否调整文本存储。

### 任务 4 · 降低双向滚动同步开销

**文件**　修改 `Sources/Mermark/Editor/MarkdownEditorView.swift`、[PreviewWebView.swift](../Sources/Mermark/Preview/PreviewWebView.swift)、[preview.js](../Sources/Mermark/Resources/preview.js)。新增 `Tests/PreviewCheck/main.swift` 作为本地 WKWebView 集成测试入口。

**接口**　沿用 `SourceScrollPosition(line:fraction:)`。新增 `window.mermarkSetScrollSync(enabled)`，由 Swift 在页面就绪及模式变化时调用。继续使用现有 `previewScrolled` 消息。

- [x] 写 `testScrollSyncModes` 和 `testScrollAfterResize`。纯预览滚动 100 次应发出 0 条同步消息，分栏下缩放窗口、加载本地图片后仍能定位到同一来源块。
- [x] 执行 `./scripts/check.sh`，确认现有纯预览页面仍上报滚动消息。用测试页直接计数，不能只检查 Swift 是否接收。
- [x] 原生侧复用任务 1 的行索引，布局请求缩小到可视区或目标行。网页端缓存按源码行及页面位置排序的块映射，按帧合并和二分定位。渲染、图片、字体、图表及尺寸变更时重算失效位置。
- [x] 再跑集成测试和分栏双向滚动。检查定位不振荡、无重复回传，记录离屏定位偏差，验证关闭分栏后同步停止。
- [x] 用可见窗口复测双向各 30 秒的 WebKit 绘制回调间隔，记录超过 33.3 ms 的间隔及定位误差。
- [x] 单独提交滚动优化，建议 `perf: limit scroll synchronization to visible split views`。

### 任务 5 · 保证最新预览并减少页面重建

**文件**　修改 `Sources/Mermark/Preview/PreviewWebView.swift`、`Sources/Mermark/Resources/preview.js`、`Sources/Mermark/Preview/PreviewController.swift`、`Tests/PreviewCheck/main.swift`、`docs/DEVELOPMENT.md`。

**接口**　`window.mermarkRender({markdown, baseDirectory, revision})`，`previewRendered` 与 `previewError` 均回传 `revision`。当前页内用递增版本识别新旧，重新加载页面时作废旧回执。导出前等待目标版本完成，渲染失败须告知用户。

- [x] 写 `testUndoBeforeDebounce` 和 `testLateRender`。已显示 A，输入 B 后马上撤销回 A，等待 B 原定触发时间后界面仍应为 A。再覆盖首次空占位、真实清空和连续快速输入后立即导出。
- [x] 执行 `./scripts/check.sh`。使用可控时钟或暂停渲染回执，确认过期任务未被取消时检查能失败。
- [x] 先取消旧排队任务，再判断能否复用结果。保留用户预览延迟设置，默认 150 ms。将 Markdown 直接作为 WebKit 参数提交，Swift 和 JavaScript 两端只接受最新版本。更新开发指南中的消息约定。
- [x] 保留整篇解析作为正确性基准。比较清洗后的块结构，同步应用清洗后的变更，复用未变化节点并更新行映射。脚注、引用链接、重复标题、列表或表格导致跨块依赖不明确时整篇更新。查找和导出始终覆盖全文。
- [x] 执行 `./scripts/check.sh` 与 `./scripts/benchmark.sh --suite preview`。将增量结果与全量结果对照，核对锚点、查找、相对图片、HTML 与 PDF。普通预览采用 150 ms 防抖时，离屏布局至测试回调 P95 < 200 ms。
- [x] 在可见预览窗口复测最后一次提交至 WebKit 下一绘制机会的 P95。
- [x] 单独提交调度和页面更新改动，建议 `perf: render the latest revision and reuse unchanged blocks`。

### 任务 6 · Mermaid 按需加载和复用

**文件**　修改 [preview.html](../Sources/Mermark/Resources/preview.html)、`Sources/Mermark/Resources/preview.js`、`Sources/Mermark/Resources/diagrams.js` 和 `Tests/PreviewCheck/main.swift`。沿用内置 `vendor/mermaid.min.js`。

**接口**　`ensureMermaid() -> Promise` 只加载一次本地脚本。`renderMermaidBlocks(revision)` 先检查图表块，再按图表源码、主题、渲染配置和运行时版本判断是否可复用。

- [x] 写 `testNoDiagramRuntime`、`testUnchangedDiagramReuse` 和 `testDiagramIsolation`。无图冷启动的运行时加载次数为 0。20 张不同图中仅改正文应新增 0 次图表渲染，改其中一张应新增 1 次。
- [x] 运行 `./scripts/check.sh`，复现同步加载，再验证只改正文及只改一张图的重绘次数。
- [x] 无图跳过加载与初始化。有图按需加载，图表变更单独防抖，建议默认 300 ms。正文和图表均从最后一次编辑开始计时，避免叠加两次等待。用户主动设置更长延迟时单独报告结果。
- [x] 复用当前文档内未变的图表节点，保留缩放和平移。相同源码的多个实例保持独立 SVG 标识与事件。主题变更失效，删除节点时解绑监听并释放缓存。语法出错时保留上次成功图、提示该图过期，导出不得悄悄混入旧结果。
- [x] 运行预览基准和完整检查。使用本地资源在离屏 WebKit 复核亮暗主题、重复图表、坏图与好图并存、恢复有效源码、复制、放大和 HTML/PDF/SVG 导出。单图首次加载与含防抖的重复编辑分开报告。
- [x] 使用本地资源在可见窗口复测单图编辑到 WebKit 绘制机会的延迟。
- [ ] 在真实窗口断网环境复测图表交互。
- [x] 单独提交图表优化，建议 `perf: load Mermaid on demand and reuse unchanged diagrams`。

### 任务 7 · 复测与 Rust 决策

**交付物**　实施阶段新增 `plan/mermark-performance-results.md`，记录相同样本下的前后数据、未达标项、性能采样和技术决策。默认不向 `Package.swift` 添加 Rust 依赖。

- [x] 执行完整检查与 `./scripts/benchmark.sh --suite all`，记录可见窗口预览、滚动和大文档结果，以及慢帧的 AppKit 采样。
- [ ] 补测正式首页冷启动与 1 MB 文件打开各 10 次，并刷新当前版本的空闲 CPU 和内存数据。
- [x] 记录本轮保留 Swift 的决定。已测慢尾优先关注原生滚动、TextKit 2 视口排版和高度估算。
- [ ] 仅当同一个纯计算模块在重复采样中占未达标操作总耗时的 30% 以上，再在独立实验中比较优化后的 Swift 与 Rust。候选包括 Markdown 解析、文本索引和大型文档搜索。
- [ ] 对照实验使用相同输入、相同输出语义和优化级别，计入字符串转换、跨语言调用、内存分配和回传。建议仅在结果一致、目标操作端到端 P95 至少下降 20%、两种架构均能构建且内存无明显回退时提议接入。30% 和 20% 是本轮建议的决策阈值。
- [x] 提交首轮复测报告及结论，建议 `docs: record Mermark performance results and runtime decision`。若决定采用 Rust，另列模块边界、打包与回退方案。

## 6. 验证与回退

**现有命令**　在仓库根目录执行。若当前机器默认 SDK 报 `SwiftUIMacros.StateMacro` 缺失，可用已验证的本机 SDK 覆盖该次构建。

```bash
./scripts/check.sh
# 本机兼容工具链，按需替代上一条命令
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ./scripts/check.sh
```

**任务 0 完成后新增的命令**　用于记录性能。每次报告均须指明实际运行的架构，不能把成功编译当成对应平台的性能数据。

```bash
./scripts/benchmark.sh --suite editor
./scripts/benchmark.sh --suite preview
./scripts/benchmark.sh --suite all
```

**发布前检查**　`./scripts/check.sh` 输出 `All checks passed.`，核对 arm64、x86_64 和 Universal 产物及签名。再执行离线、明暗主题、中文组字、保存重开、撤销、四窗口恢复、查找、导出与本地资源权限检查。记录仍未实测的系统或架构。

**回退方式**　保持文稿与偏好设置格式兼容。索引不一致时从当前文本重建，增量渲染无法保证一致性时回到完整清洗与渲染。若某个阶段出现内容丢失、错误导出或主线程阻塞，撤回该项独立改动并复测，保留 0.2.5 的反引号修复。恢复测试不得清除用户原有的窗口恢复或自动保存数据。

## 附录 · 复用本次编辑器基准样本

任务 0 可把以下片段放入 `Tests/PerformanceCheck/Fixtures.swift`。使用 `50`、`250`、`1024` 作为目标 KiB，保留完整段落。实际字节数以第 1 节的表格为准。原生测试视图宽 640 pt、高 480 pt，字号 22 pt，启用非连续布局。行列查询取靠近文末的有效字符边界，不包含设置选区的时间。

~~~swift
import Foundation

func makeEditorFixture(targetKiB: Int) -> String {
    let para = "这是段落示例，研究本地离线编辑器的输入响应和预览速度。每次修改一行时，重点是保留其他段落的显示效果，并稳定支持中文、英文、数字和标点。The quick brown fox jumps over the lazy dog.\n\n"
    let block = "## 一节 Markdown 示例\n\n" + String(repeating:para,count:6) + "- 项目一，包含 `example` 与 [链接](./local.md)\n- 项目二，中文正文\n\n```swift\nlet example = 42\n```\n\n"
    let count = targetKiB * 1024 / block.utf8.count
    return String(repeating: block, count: count) + para.trimmingCharacters(in: .newlines)
}

// 在测试入口核对生成结果
// [50, 250, 1024].map { makeEditorFixture(targetKiB: $0).utf8.count }
// 预期 [50589, 255213, 1047725]
~~~
