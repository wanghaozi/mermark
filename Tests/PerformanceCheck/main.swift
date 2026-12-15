import AppKit

@main
struct PerformanceCheck {
    @MainActor
    static func main() {
        do {
            try run()
        } catch {
            FileHandle.standardError.write(Data("Benchmark failed: \(error)\n".utf8))
            exit(1)
        }
    }

    @MainActor
    static func run() throws {
        var args = CommandLine.arguments.dropFirst()
        if args.count == 2, args.first == "--validate" {
            try validateReport(Data(contentsOf: URL(fileURLWithPath: args.last!)))
            print("Report validated.")
            return
        }
        var suite = ""
        var count = 100
        var baseline = false
        while let option = args.popFirst() {
            switch option {
            case "--suite": suite = args.popFirst() ?? ""
            case "--samples": count = Int(args.popFirst() ?? "") ?? 0
            case "--baseline": baseline = true
            default: throw BenchmarkError.invalid("Unknown option: \(option)")
            }
        }
        guard ["all", "editor", "preview"].contains(suite), count > 0 else {
            throw BenchmarkError.invalid("Use --suite editor|preview|all [--samples N] [--baseline]")
        }
        #if USE_LINE_INDEX
        let mode = baseline ? "prefix.split" : "LineIndex"
        #else
        baseline = true
        let mode = "prefix.split"
        #endif

        let env = ProcessInfo.processInfo.environment
        guard let build = env["BENCH_BUILD_VERSION"], let toolchain = env["BENCH_TOOLCHAIN"],
              let sdk = env["SDKROOT"], let flags = env["BENCH_FLAGS"], let hash = env["BENCH_SOURCES"] else {
            throw BenchmarkError.invalid("Use scripts/benchmark.sh to capture the build environment")
        }
        let date = ISO8601DateFormatter().string(from: Date())
        let file = ".build/performance/\(build)-\(date.replacingOccurrences(of: ":", with: ""))-\(suite)-\(mode)-\(getpid()).json"
        var rows: [Measurement] = []
        var missing = ["realWindow": "未测（离屏测试不包含实际窗口、输入法候选、SwiftUI 页面刷新和屏幕绘制）"]
        _ = NSApplication.shared
        if suite != "preview" {
            let mixed = [50, 250, 1024].map(Fixture.editor)
            guard mixed.map(\.bytes) == [50589, 255213, 1047725] else {
                throw BenchmarkError.invalid("Mixed fixtures differ from the plan")
            }
            func measure(_ input: Fixture, stress: Bool) throws {
                print("Editor \(mode) \(input.name) · \(input.bytes) bytes / \(input.lines) lines")
                rows += try autoreleasepool {
                    try editorProbe(input, count: stress ? 1 : count,
                                    warmups: stress ? 0 : min(count, 5), baseline: baseline)
                }
            }
            for input in mixed { try measure(input, stress: false) }
            for input in Fixture.stress() { try measure(input, stress: true) }
            #if USE_HIGHLIGHT_SCANNER
            rows += try editingEvents(Fixture.editor(1024), count: count, warmups: min(count, 5))
            #endif
        }
        if suite != "editor" {
            missing["visiblePreview"] = "未测（离屏 WebKit 以定时器代替动画帧，仅测 DOM 布局，不含生产防抖、真实绘制和屏幕合成）"
            let preview = PreviewProbe()
            for input in try Fixture.preview() {
                print("WebKit \(input.name) · \(input.diagrams) diagrams")
                rows += try preview.run(input, count: input.diagrams > 1 ? min(count, 3) : count)
            }
        }
        #if arch(arm64)
        let architecture = "arm64"
        #else
        let architecture = "x86_64"
        #endif
        let report = BenchmarkReport(
            buildVersion: build, dateUTC: date, suite: suite, architecture: architecture,
            os: ProcessInfo.processInfo.operatingSystemVersionString, swift: toolchain,
            sdk: (sdk as NSString).lastPathComponent, buildFlags: flags,
            sourceSHA256: hash, cursorAlgorithm: mode, measurements: rows, unmeasured: missing
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(report)
        try testReportCoverage(data)
        try data.write(to: URL(fileURLWithPath: file), options: .atomic)
        print("Report: \(file)")
    }
}
