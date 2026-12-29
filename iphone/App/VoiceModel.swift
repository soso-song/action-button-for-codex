import ActivityKit
import AVFoundation
import Link
import UIKit

/// Everything between "start talking" and "here is the answer". There is one question at a time.
@MainActor final class VoiceModel: ObservableObject {
    static let shared = VoiceModel()
    private enum Key {
        static let chat = "chat"
        static let ticket = "ticket"
    }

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
    private(set) var turn: Turn?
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
         send: @escaping (Request) async throws -> Reply = Connection.send) {
        self.store = store
        self.pause = pause
        self.giveUp = giveUp
        self.send = send
        chat = store.string(forKey: Key.chat)
        // Nothing records when the app has only just started, whatever a card from last time says.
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
            store.set(chat, forKey: Key.chat)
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
        let new = Turn(id: UUID().uuidString.lowercased(), fromShortcut: fromShortcut)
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
        await activity?.update(.init(state: .init(recording: true), staleDate: nil))
    }

    func begin(_ new: Turn) {
        new.began = Date()
        turn = new
        recording = true
        message = nil
        answer = nil
        UIApplication.shared.isIdleTimerDisabled = !new.fromShortcut
    }

    /// Only the person's own tap calls this with `send: true`. An old card cannot touch a newer recording.
    func finish(_ id: String, send: Bool) {
        guard recording, let turn, turn.id == id else { return }
        let audio = stopRecording()
        let place = PlaceFinder.shared.finish(send: send)
        let pictures = collector?.finish(send: send) ?? []
        guard send else { close(turn, .nothing); return }
        guard let audio, !audio.isEmpty else { close(turn, .problem(Trouble.silence.localizedDescription)); return }
        submit(turn, .submit(id, audio: audio, place: place, pictures: pictures))
    }

    /// A phone call or another app took the microphone. Half a question is never sent.
    private func lost(_ turn: Turn) {
        guard recording, self.turn === turn else { return }
        _ = stopRecording()
        _ = PlaceFinder.shared.finish(send: false)
        _ = collector?.finish(send: false)
        close(turn, .problem(Trouble.interrupted.localizedDescription))
        if turn.fromShortcut { ShowRecording.reload() }
    }

    private func stopRecording() -> Data? {
        recording = false
        level = 0
        UIApplication.shared.isIdleTimerDisabled = false
        return recorder.stop()
    }

    // Sending and waiting ----------------------------------------------------------------------

    func submit(_ turn: Turn, _ upload: Request) {
        guard self.turn === turn, !waiting else { return }
        recording = false
        waiting = true
        turn.submitted()
        turn.upload = upload
        hideActivity(turn)
        // Covers the upload if the app leaves the screen. The shortcut covers the waiting.
        background = UIApplication.shared.beginBackgroundTask { [weak self] in
            Task { @MainActor in self?.endBackground() }
        }
        if turn.fromShortcut { store.set(turn.id, forKey: Key.ticket) }
        turn.network = Task { [weak self] in await self?.deliver(turn) }
    }

    /// If iOS closed the app while the shortcut kept going, carry on with the same question.
    /// Only its id was kept: no sound, no answer, nothing that could be sent again.
    func pickUp(_ ticket: String) -> Turn? {
        guard !ticket.isEmpty, !busy, store.string(forKey: Key.ticket) == ticket else { return nil }
        let turn = Turn(id: ticket, fromShortcut: true)
        self.turn = turn
        turn.submitted()
        turn.received()
        waiting = true
        turn.network = Task { [weak self] in await self?.deliver(turn) }
        return turn
    }

    func forget(_ ticket: String) {
        if store.string(forKey: Key.ticket) == ticket { store.removeObject(forKey: Key.ticket) }
    }

    /// The person stopped the shortcut, or iOS dropped it. What the Mac already has stays in the chat.
    func abandon(_ turn: Turn) {
        guard self.turn === turn else { return }
        turn.dismiss()
        if recording { finish(turn.id, send: false) } else { close(turn, .nothing) }
    }

    /// The recording is sent again only when it certainly did not arrive. In every other case the
    /// Mac is asked about the question's id first, so one question never becomes two.
    private func deliver(_ turn: Turn) async {
        var failures = 0, sends = 0
        var failing = ContinuousClock.now  // since when nothing has got through
        while self.turn === turn, !Task.isCancelled {
            let started = ContinuousClock.now
            let upload = turn.custody == .notSent ? turn.upload : nil
            do {
                if upload != nil {
                    turn.attempting()
                    sends += 1
                }
                let status = Request(action: "status", id: turn.id, waitMs: turn.custody == .received ? 12_000 : nil)
                let reply = try await send(upload ?? status)
                guard self.turn === turn, !Task.isCancelled else { return }
                guard reply.id == turn.id else { throw LinkError.invalid }
                failures = 0
                switch reply.state {
                case "complete":
                    arrived(turn)
                    close(turn, .answer(reply.answer ?? ""))
                    return
                case "rejected":
                    close(turn, .problem(reply.message ?? Trouble.lost.localizedDescription))
                    return
                case "pending":
                    let known = turn.custody == .received
                    arrived(turn)
                    if turn.fromShortcut { endBackground() }
                    // The Mac has already waited for us. Ask again at once.
                    if !known || started.duration(to: .now) >= pause { continue }
                case "unknown" where reply.missing == true:
                    guard turn.custody != .received, sends < 3 else {
                        close(turn, .problem((turn.custody == .received ? Trouble.lost : .unsure).localizedDescription))
                        return
                    }
                    turn.notSent()
                default:
                    break
                }
            } catch {
                guard self.turn === turn, !Task.isCancelled else { return }
                let unsent = [.unreachable, .wrongMac, .notPaired].contains(error as? LinkError) || error is Trouble
                if upload != nil && unsent {
                    turn.notSent()
                    sends -= 1
                }
                if failures == 0 { failing = .now }
                let hopeless = unsent && (error as? LinkError) != .unreachable
                // Before the Mac has the question, somebody is standing there waiting. After that, patience is free.
                if hopeless || (turn.custody != .received && failing.duration(to: .now) > giveUp) {
                    close(turn, .problem(turn.custody == .notSent
                        ? String(localized: "\(Trouble.text(for: error)) Nothing was sent.")
                        : Trouble.unsure.localizedDescription))
                    return
                }
                failures = min(4, failures + 1)
            }
            do { try await Task.sleep(for: pause * (1 << max(0, failures - 1))) } catch { return }
        }
    }

    private func arrived(_ turn: Turn) {
        if turn.custody != .received { collector?.remember() }
        turn.received()
    }

    private func close(_ turn: Turn, _ outcome: Turn.Outcome) {
        guard self.turn === turn else { return }
        hideActivity(turn)
        self.turn = nil
        waiting = false
        if outcome == .nothing { forget(turn.id) }
        if !turn.fromShortcut, let text = outcome.text {
            if case .answer = outcome { answer = Answer(id: turn.id, text: text) } else { message = text }
        }
        // Take the Live Activity away before the shortcut moves on and iOS suspends the app.
        let hiding = turn.cleanup
        turn.cleanup = Task {
            await hiding?.value
            endBackground()
        }
        turn.resolve(outcome)
    }

    private func endBackground() {
        let task = background
        background = .invalid
        if task != .invalid { UIApplication.shared.endBackgroundTask(task) }
    }

    // The red microphone in the Dynamic Island ---------------------------------------------------

    private func showActivity(_ turn: Turn) throws {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { throw Trouble.liveActivities }
        activity = try Activity.request(attributes: QuestionActivity(id: turn.id, start: Date()),
                                        content: .init(state: .init(recording: false), staleDate: nil))
    }

    private func hideActivity(_ turn: Turn) {
        guard let card = activity, card.attributes.id == turn.id else { return }
        activity = nil
        turn.cleanup = Task { await card.end(nil, dismissalPolicy: .immediate) }
    }
}
