import Foundation

/// Takes one question to the Mac and waits there for its answer.
///
/// The recording is sent again only when it certainly did not arrive. In every other case the
/// Mac is asked about the question's id first, so one question never becomes two.
struct Courier {
    var pause = Duration.seconds(2)
    var giveUp = Duration.seconds(60)
    var send: (Request) async throws -> Reply = MacConnection.send

    /// `pending` runs each time the Mac says that it has the question. Returns nil if nobody is waiting any more.
    @MainActor func deliver(_ question: Question, pending: () -> Void) async -> Question.Outcome? {
        var failures = 0, sends = 0
        var failing = ContinuousClock.now  // since when nothing has got through
        while !Task.isCancelled {
            let started = ContinuousClock.now
            let upload = question.custody == .notSent ? question.upload : nil
            do {
                if upload != nil {
                    question.attempting()
                    sends += 1
                }
                let status = Request(action: "status", id: question.id, waitMs: question.custody == .received ? 12_000 : nil)
                let reply = try await send(upload ?? status)
                guard !Task.isCancelled else { return nil }
                guard reply.id == question.id else { throw LinkError.invalid }
                failures = 0
                switch reply.state {
                case "complete":
                    return .answer(reply.answer ?? "")
                case "rejected":
                    return .problem(reply.message ?? Trouble.unsure.localizedDescription)
                case "pending":
                    let known = question.custody == .received
                    pending()
                    // The Mac has already waited for us. Ask again at once.
                    if !known || started.duration(to: .now) >= pause { continue }
                case "unknown" where reply.missing == true:
                    guard question.custody != .received, sends < 3 else {
                        return .problem(Trouble.unsure.localizedDescription)
                    }
                    question.notSent()
                default:
                    break
                }
            } catch {
                guard !Task.isCancelled else { return nil }
                let unsent = [.unreachable, .wrongMac, .notPaired].contains(error as? LinkError) || error is Trouble
                if upload != nil && unsent {
                    question.notSent()
                    sends -= 1
                }
                if failures == 0 { failing = .now }
                let hopeless = unsent && (error as? LinkError) != .unreachable
                // Before the Mac has the question, somebody is standing there waiting. After that, patience is free.
                if hopeless || (question.custody != .received && failing.duration(to: .now) > giveUp) {
                    return .problem(question.custody == .notSent
                        ? String(localized: "\(Trouble.text(for: error)) Nothing was sent.")
                        : Trouble.unsure.localizedDescription)
                }
                failures = min(4, failures + 1)
            }
            do { try await Task.sleep(for: pause * (1 << max(0, failures - 1))) } catch { return nil }
        }
        return nil
    }
}
