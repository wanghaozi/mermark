import Foundation

/// Tracks the latest document sent to one preview page, including work still
/// in the debounce interval. All callbacks run on the main actor.
@MainActor
final class PreviewRenderQueue {
    struct Request {
        let markdown: String
        let baseDirectory: URL?
        let revision: Int
        var diagramDelayMilliseconds: Double = 0
    }

    struct Ticket: Equatable {
        let revision: Int
        let pageID: String
    }

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    var onExpect: ((Ticket) -> Void)?
    var onSubmit: ((Request, Ticket) -> Void)?
    private(set) var latest: Request?
    private(set) var isReady = false
    private(set) var completed: Ticket?
    private var submitted: Ticket?
    private var failure: Failure?
    private var pageID = UUID().uuidString
    private var changeID: UUID?
    private var revision = 0
    private var editedAt = ContinuousClock.now
    private var work: Task<Void, Never>?
    private let delay: () -> Duration

    init(delay: @escaping () -> Duration = {
        let milliseconds = UserDefaults.standard.double(forKey: "previewDebounceMilliseconds")
        return .seconds(milliseconds.isFinite && milliseconds > 0 ? milliseconds / 1000 : 0.15)
    }) {
        self.delay = delay
    }

    func update(markdown: String, baseDirectory: URL?, changeID: UUID) {
        guard self.changeID != changeID || latest?.baseDirectory != baseDirectory else { return }
        self.changeID = changeID
        work?.cancel()
        work = nil
        revision += 1
        editedAt = .now
        latest = Request(markdown: markdown, baseDirectory: baseDirectory, revision: revision)
        failure = nil
        guard isReady else { return }
        announceLatest()
        let interval = delay()
        work = Task { [weak self] in
            try? await Task.sleep(for: interval)
            guard !Task.isCancelled else { return }
            self?.submitLatest()
        }
    }

    func pageDidStart() {
        work?.cancel()
        work = nil
        pageID = UUID().uuidString
        isReady = false
        submitted = nil
        completed = nil
        failure = nil
    }

    func pageDidBecomeReady() {
        guard !isReady else { return }
        isReady = true
        announceLatest()
        submitLatest()
    }

    func pageDidFail(_ message: String) {
        failure = Failure(message: message)
    }

    func invalidate() {
        work?.cancel()
        work = nil
        latest = nil
        submitted = nil
        completed = nil
        isReady = false
        changeID = nil
        onExpect = nil
        onSubmit = nil
        pageID = UUID().uuidString
        failure = Failure(message: "预览窗口已关闭。")
    }

    private var latestTicket: Ticket? {
        latest.map { Ticket(revision: $0.revision, pageID: pageID) }
    }

    private func announceLatest() {
        if let latestTicket { onExpect?(latestTicket) }
    }

    private func submitLatest() {
        guard isReady, var request = latest, let ticket = latestTicket, submitted != ticket else { return }
        if submitted != nil {
            // The 300 ms budget starts at the edit, just like the body delay.
            let remaining = max(.zero, .milliseconds(300) - editedAt.duration(to: .now)).components
            request.diagramDelayMilliseconds = Double(remaining.seconds) * 1000
                + Double(remaining.attoseconds) / 1e15
        }
        submitted = ticket
        onSubmit?(request, ticket)
    }

    func beginRendering(_ ticket: Ticket) {
        guard ticket == latestTicket, ticket == submitted else { return }
        completed = nil
        failure = nil
    }

    func receive(_ ticket: Ticket, error: String? = nil, diagramError: String? = nil) {
        guard ticket == latestTicket, ticket == submitted else { return }
        if let error {
            failure = Failure(message: error)
            completed = nil
        } else {
            failure = diagramError.map { Failure(message: $0) }
            completed = ticket
        }
    }

    func isCurrent(_ ticket: Ticket) -> Bool {
        isLatest(ticket) && ticket == completed && failure == nil
    }

    func isLatest(_ ticket: Ticket) -> Bool {
        ticket == latestTicket
    }

    func prepareForExport() async throws -> Ticket {
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(15)
        work?.cancel()
        work = nil
        while clock.now < deadline {
            try Task.checkCancellation()
            if let failure { throw failure }
            submitLatest()
            if let completed, isCurrent(completed) { return completed }
            try await Task.sleep(for: .milliseconds(15))
        }
        throw Failure(message: "等待最新预览完成超时，请重试导出。")
    }
}
