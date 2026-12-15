import Foundation

enum BenchmarkError: Error, CustomStringConvertible {
    case invalid(String)
    var description: String { switch self { case .invalid(let text): return text } }
}

// Failure cases use the same decoder as --validate and the on-disk reports.
func testReportCoverage(_ report: Data) throws {
    try validateReport(report)
    let root = try JSONSerialization.jsonObject(with: report) as! [String: Any]
    for key in ["durationsMs", "bytes", "buildVersion", "operation", "validCount", "timeoutCount"] {
        var incomplete = root
        if key == "buildVersion" {
            incomplete.removeValue(forKey: key)
        } else {
            var results = root["measurements"] as! [[String: Any]]
            results[0].removeValue(forKey: key)
            incomplete["measurements"] = results
        }
        let data = try JSONSerialization.data(withJSONObject: incomplete)
        do { try validateReport(data) }
        catch { continue }
        throw BenchmarkError.invalid("testReportCoverage accepted a report missing \(key)")
    }
}

struct Measurement: Codable {
    let fixture: String
    let sha256: String
    let bytes: Int
    let lines: Int
    let diagrams: Int
    let operation: String
    let warmups: Int
    let validCount: Int
    let timeoutCount: Int
    let timeoutSamples: [Int]
    let durationsMs: [Double]
    let medianMs: Double?
    let p95Ms: Double?
    let maxMs: Double?
    let status: String

    init(_ fixture: Fixture, _ operation: String, warmups: Int, ms: [Double], timeouts: [Int] = []) {
        self.fixture = fixture.name
        sha256 = fixture.sha256
        bytes = fixture.bytes
        lines = fixture.lines
        diagrams = fixture.diagrams
        self.operation = operation
        self.warmups = warmups
        validCount = ms.count
        timeoutCount = timeouts.count
        timeoutSamples = timeouts
        durationsMs = ms
        let sorted = ms.sorted()
        let n = sorted.count
        medianMs = n > 0 ? (sorted[(n - 1) / 2] + sorted[n / 2]) / 2 : nil
        // Do not turn a timed-out run or a short stress probe into a passing P95.
        p95Ms = n >= 100 && timeouts.isEmpty ? sorted[(95 * n - 1) / 100] : nil
        maxMs = sorted.last
        status = !timeouts.isEmpty ? "timeout" : (n == 0 ? "未测" : "measured")
    }
}

struct BenchmarkReport: Codable {
    let buildVersion: String
    let dateUTC: String
    let suite: String
    let architecture: String
    let os: String
    let swift: String
    let sdk: String
    let buildFlags: String
    let sourceSHA256: String
    let cursorAlgorithm: String
    let measurements: [Measurement]
    let unmeasured: [String: String]
}

func validateReport(_ data: Data) throws {
    let report = try JSONDecoder().decode(BenchmarkReport.self, from: data)
    guard !report.buildVersion.isEmpty, !report.measurements.isEmpty else {
        throw BenchmarkError.invalid("Missing build or measurements")
    }
    for row in report.measurements {
        guard row.bytes > 0, row.lines > 0, row.sha256.count == 64, !row.operation.isEmpty,
              row.validCount == row.durationsMs.count, row.timeoutCount == row.timeoutSamples.count,
              row.durationsMs.allSatisfy({ $0.isFinite && $0 >= 0 }),
              row.status == (row.timeoutCount > 0 ? "timeout" : (row.validCount > 0 ? "measured" : "未测"))
        else { throw BenchmarkError.invalid("Invalid metric \(row.fixture)/\(row.operation)") }
    }
}

func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }

func elapsed(since start: UInt64) -> Double { Double(now() - start) / 1_000_000 }
