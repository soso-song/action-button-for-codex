import ActivityKit
import AVFoundation
import UIKit

/// Everything between "start talking" and "here is the answer". There is one question at a time.
@MainActor final class Asker: ObservableObject {
    static let shared = Asker()
    private static let chatKey = "chat"

    @Published private(set) var starting = false
    @Published private(set) var recording = false
    @Published private(set) var waiting = false
    @Published private(set) var level = 0.0
    /// The name of the chat that answers, once the Mac has said that everything works.
    @Published private(set) var chat: String?
    /// Why the Mac did not answer the last check, if it did not.
    @Published private(set) var connection: String?
    /// What went wrong with a question that was asked in the app.
    @Published var message: String?
    @Published var answer: Answer?
    private(set) var question: Question?
    var busy: Bool { starting || recording || waiting }

    private let recorder = Recorder()
    var collector: PictureCollector?
    private var activity: Activity<QuestionActivity>?
    private var background = UIBackgroundTaskIdentifier.invalid
    private let store: UserDefaults
    private let pause: Duration
    private let giveUp: Duration
    private let send: (Request) async throws -> Reply

    init(store: UserDefaults = .standard, pause: Duration = .seconds(2), giveUp: Duration = .seconds(60),
         send: @escaping (Request) async throws -> Reply = MacConnection.send) {
        self.store = store
        self.pause = pause
        self.giveUp = giveUp
        self.send = send
        chat = store.string(forKey: Self.chatKey)
        // Nothing records when the app has only just started. Clear away what a crash may have left.
        try? FileManager.default.removeItem(at: Recorder.file)
        let old = Activity<QuestionActivity>.activities
        Task { for card in old { await card.end(nil, dismissalPolicy: .immediate) } }
    }

    /// Asks the Mac whether everything works. The first call also makes iOS ask about the local network.
    @discardableResult func check() async -> Bool {
        do {
            let reply = try await send(Request(action: "probe"))
            guard reply.state == "ready" else {
                connection = reply.message
                return false
            }
            chat = reply.message
            store.set(chat, forKey: Self.chatKey)
            connection = nil
            return true
        } catch {
            connection = Trouble.text(for: error)
            return false
        }
    }

    // Recording ------------------------------------------------------------------------------

    func start(fromShortcut: Bool = false, retry: (() async throws -> Void)? = nil) async throws {
        guard !busy else { throw Trouble.busy }
        guard chat != nil else { throw Trouble.setup }
        guard AVAudioApplication.shared.recordPermission == .granted else { throw Trouble.microphone }
        starting = true
        defer { starting = false }
        let asked = Date()
        let new = Question(id: UUID().uuidString.lowercased(), fromShortcut: fromShortcut)
        do {
            // iOS lets an app record in the background only while it shows a Live Activity.
            if fromShortcut { try showActivity(new) } else { try? showActivity(new) }
            try await MicStart.run(otherAudio: { recorder.otherAudio }, retry: retry) { path in
                try await recorder.begin(path, level: { [weak self] in self?.level = $0 },
                                         lost: { [weak self] in self?.lost(new) })
            }
            try Task.checkCancellation()
        } catch {
            _ = recorder.stop()
            hideActivity(new)
            await new.cleanup?.value
            throw error is Trouble || error is CancellationError ? error : Trouble.capture
        }
        begin(new)
        PlaceFinder.shared.start()
        collector = PictureCollector(store: store)
        collector?.start(asked: asked)
        await activity?.update(.init(state: .init(since: new.began), staleDate: nil))
    }

    func begin(_ new: Question) {
        new.began = Date()
        question = new
        recording = true
        message = nil
        answer = nil
        UIApplication.shared.isIdleTimerDisabled = !new.fromShortcut
    }

    /// Only the person's own tap calls this with `send: true`. An old card cannot touch a newer recording.
    func finish(_ id: String, send: Bool) {
        guard recording, let question, question.id == id else { return }
        let audio = stopRecording()
        let place = PlaceFinder.shared.finish(send: send)
        let pictures = collector?.finish(send: send) ?? []
        guard send else { close(question, .nothing); return }
        guard let audio, !audio.isEmpty else { close(question, .problem(Trouble.silence.localizedDescription)); return }
        submit(question, .submit(id, audio: audio, place: place, pictures: pictures))
    }

    /// A phone call or another app took the microphone. Half a question is never sent.
    private func lost(_ question: Question) {
        guard recording, self.question === question else { return }
        _ = stopRecording()
        _ = PlaceFinder.shared.finish(send: false)
        _ = collector?.finish(send: false)
        close(question, .problem(Trouble.interrupted.localizedDescription))
        if question.fromShortcut { ShowRecording.reload() }
    }

    private func stopRecording() -> Data? {
        recording = false
        level = 0
        UIApplication.shared.isIdleTimerDisabled = false
        return recorder.stop()
    }

    // Sending and waiting ----------------------------------------------------------------------

    func submit(_ question: Question, _ upload: Request) {
        guard self.question === question, !waiting else { return }
        recording = false
        waiting = true
        question.submitted()
        question.upload = upload
        hideActivity(question)
        // Covers the upload if the app leaves the screen. The shortcut covers the waiting.
        background = UIApplication.shared.beginBackgroundTask { [weak self] in self?.endBackground() }
        question.network = Task { [weak self] in await self?.deliver(question) }
    }

    /// The person stopped the shortcut, or iOS dropped it. What the Mac already has stays in the chat.
    func abandon(_ question: Question) {
        guard self.question === question else { return }
        question.dismiss()
        if recording { finish(question.id, send: false) } else { close(question, .nothing) }
    }

    /// The recording is sent again only when it certainly did not arrive. In every other case the
    /// Mac is asked about the question's id first, so one question never becomes two.
    private func deliver(_ question: Question) async {
        var failures = 0, sends = 0
        var failing = ContinuousClock.now  // since when nothing has got through
        while self.question === question, !Task.isCancelled {
            let started = ContinuousClock.now
            let upload = question.custody == .notSent ? question.upload : nil
            do {
                if upload != nil {
                    question.attempting()
                    sends += 1
                }
                let status = Request(action: "status", id: question.id, waitMs: question.custody == .received ? 12_000 : nil)
                let reply = try await send(upload ?? status)
                guard self.question === question, !Task.isCancelled else { return }
                guard reply.id == question.id else { throw LinkError.invalid }
                failures = 0
                switch reply.state {
                case "complete":
                    arrived(question)
                    close(question, .answer(reply.answer ?? ""))
                    return
                case "rejected":
                    close(question, .problem(reply.message ?? Trouble.unsure.localizedDescription))
                    return
                case "pending":
                    let known = question.custody == .received
                    arrived(question)
                    if question.fromShortcut { endBackground() }
                    // The Mac has already waited for us. Ask again at once.
                    if !known || started.duration(to: .now) >= pause { continue }
                case "unknown" where reply.missing == true:
                    guard question.custody != .received, sends < 3 else {
                        close(question, .problem(Trouble.unsure.localizedDescription))
                        return
                    }
                    question.notSent()
                default:
                    break
                }
            } catch {
                guard self.question === question, !Task.isCancelled else { return }
                let unsent = [.unreachable, .wrongMac, .notPaired].contains(error as? LinkError) || error is Trouble
                if upload != nil && unsent {
                    question.notSent()
                    sends -= 1
                }
                if failures == 0 { failing = .now }
                let hopeless = unsent && (error as? LinkError) != .unreachable
                // Before the Mac has the question, somebody is standing there waiting. After that, patience is free.
                if hopeless || (question.custody != .received && failing.duration(to: .now) > giveUp) {
                    close(question, .problem(question.custody == .notSent
                        ? String(localized: "\(Trouble.text(for: error)) Nothing was sent.")
                        : Trouble.unsure.localizedDescription))
                    return
                }
                failures = min(4, failures + 1)
            }
            do { try await Task.sleep(for: pause * (1 << max(0, failures - 1))) } catch { return }
        }
    }

    private func arrived(_ question: Question) {
        if question.custody != .received { collector?.remember() }
        question.received()
    }

    private func close(_ question: Question, _ outcome: Question.Outcome) {
        guard self.question === question else { return }
        hideActivity(question)
        self.question = nil
        waiting = false
        if !question.fromShortcut, let text = outcome.text {
            if case .answer = outcome { answer = Answer(id: question.id, text: text) } else { message = text }
        }
        // Take the Live Activity away before the shortcut moves on and iOS suspends the app.
        let hiding = question.cleanup
        question.cleanup = Task {
            await hiding?.value
            endBackground()
        }
        question.resolve(outcome)
    }

    private func endBackground() {
        let task = background
        background = .invalid
        if task != .invalid { UIApplication.shared.endBackgroundTask(task) }
    }

    // The red microphone in the Dynamic Island ---------------------------------------------------

    private func showActivity(_ question: Question) throws {
        guard let card = try? Activity.request(attributes: QuestionActivity(id: question.id),
                                               content: .init(state: .init(), staleDate: nil))
        else { throw Trouble.liveActivities }
        activity = card
    }

    private func hideActivity(_ question: Question) {
        guard let card = activity, card.attributes.id == question.id else { return }
        activity = nil
        question.cleanup = Task { await card.end(nil, dismissalPolicy: .immediate) }
    }
}
