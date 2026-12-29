import Foundation

/// One question, from the first recorded second to its answer.
@MainActor final class Question {
    enum Outcome: Equatable {
        case answer(String), problem(String), nothing
        /// What the person should read, if anything.
        var text: String? {
            switch self {
            case .answer(let text), .problem(let text): return text
            case .nothing: return nil
            }
        }
    }
    /// Who is responsible for the recording. Once the Mac has it, it is never sent again.
    enum Custody { case notSent, uncertain, received }

    let id: String
    let fromShortcut: Bool
    /// When the microphone went on.
    var began = Date()
    var upload: Request?
    private(set) var custody = Custody.notSent
    private(set) var outcome: Outcome?
    private(set) var dismissed = false
    private(set) var stopped = false
    var network: Task<Void, Never>?
    var cleanup: Task<Void, Never>?
    // Each caller must be able to give up on its own wait without ending anyone else's.
    private var waiters = [UUID: AsyncStream<Void>.Continuation]()

    init(id: String, fromShortcut: Bool) {
        self.id = id
        self.fromShortcut = fromShortcut
    }

    func submitted() { stopped = true }
    func attempting() { if custody != .received { custody = .uncertain } }
    func notSent() { if custody != .received { custody = .notSent } }
    func received() { custody = .received; upload = nil }
    func dismiss() { dismissed = true }

    var canKeepWaiting: Bool { !Task.isCancelled && outcome == nil && !dismissed }

    func resolve(_ result: Outcome) {
        guard outcome == nil else { return }
        upload = nil
        outcome = result
        network?.cancel()
        network = nil
        for waiter in waiters.values { waiter.finish() }
        waiters.removeAll()
    }

    /// Returns when the question is settled, or at `limit`. The question itself goes on.
    func waitForEnd(until limit: ContinuousClock.Instant? = nil) async {
        if outcome == nil, !Task.isCancelled {
            let token = UUID()
            let (stream, end) = AsyncStream<Void>.makeStream()
            waiters[token] = end
            let alarm = limit.map { instant in
                Task {
                    do { try await Task.sleep(until: instant, clock: .continuous) } catch { return }
                    end.finish()
                }
            }
            defer { alarm?.cancel(); waiters[token] = nil }
            for await _ in stream {}
        }
        await cleanup?.value
    }

    func answer(unlocked: Bool) -> Answer? {
        guard unlocked, !dismissed, !Task.isCancelled, let text = outcome?.text else { return nil }
        return Answer(id: id, text: text)
    }
}

struct Answer: Identifiable, Equatable {
    let id: String
    let text: String
}
