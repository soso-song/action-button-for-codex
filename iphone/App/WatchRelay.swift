import UIKit
import WatchConnectivity

/// Passes a question from the Apple Watch on to the Mac, and the answer back. It keeps nothing.
@MainActor final class WatchRelay: NSObject {
    static let shared = WatchRelay()
    /// How much of an answer the watch gets. A message can carry about 64 KB in all, and a letter may take two bytes.
    private static let longest = 20_000
    private let courier: Courier
    private var incoming = (id: "", sound: Data())
    private var question: Question?
    private var background = UIBackgroundTaskIdentifier.invalid

    init(courier: Courier = Courier()) { self.courier = courier }

    /// Does nothing in an app that was built without the watch app.
    func start() {
        guard WCSession.isSupported(), Bundle.main.url(forResource: "Watch", withExtension: nil) != nil else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Answers at once. The watch asks again every few seconds.
    func reply(to call: WatchCall) -> WatchReply {
        switch call {
        case let .piece(id, start, total, bytes) where question?.id != id:
            if incoming.id != id { incoming = (id, Data()) }
            if incoming.sound.count == start { incoming.sound += bytes }
            guard incoming.sound.count >= total else { return .send(from: incoming.sound.count) }
            take(id, incoming.sound)
        case let .status(id, kept) where question?.id != id:
            if kept { return .send(from: incoming.id == id ? incoming.sound.count : 0) }
            // iOS closed this app in the meantime. The Mac still has the question.
            let question = Question(id: id, fromShortcut: false)
            question.received()
            follow(question)
        case let .cancel(id):
            incoming = ("", Data())
            // The question stays known, so a late copy of its recording is ignored. What the Mac already has stays in the chat.
            if question?.id != id { follow(Question(id: id, fromShortcut: false)) }
            question?.resolve(.nothing)
        default: break
        }
        stayAwake()
        return state
    }

    /// The whole recording is here.
    func take(_ id: String, _ sound: Data) {
        guard question?.id != id else { return }
        incoming = ("", Data())
        let question = Question(id: id, fromShortcut: false)
        question.upload = .submit(id, audio: sound, place: nil, pictures: [])
        follow(question)
        stayAwake()
    }

    private var state: WatchReply {
        switch question?.outcome {
        case .answer(let text) where text.utf16.count > Self.longest:
            .answer(String(decoding: text.utf16.prefix(Self.longest), as: UTF16.self)
                + "\n\n**" + String(localized: "The rest is in the chat on your Mac.") + "**")
        case .answer(let text): .answer(text)
        case .problem(let text): .problem(text)
        case .nothing, nil: question?.custody == .received ? .waiting : .sending
        }
    }

    private func follow(_ new: Question) {
        question?.resolve(.nothing)
        question = new
        new.network = Task {
            guard let outcome = await courier.deliver(new, pending: new.received) else { return }
            new.resolve(outcome)
            // For a watch that is asleep by now. One that is awake asks by itself.
            if WCSession.default.activationState == .activated, let data = state.packed {
                try? WCSession.default.updateApplicationContext(["id": new.id, "reply": data])
            }
            rest()
        }
    }

    /// Every call from the watch gives this app about half a minute in the background.
    private func stayAwake() {
        guard background == .invalid, question?.outcome == nil else { return }
        background = UIApplication.shared.beginBackgroundTask { [weak self] in self?.rest() }
    }

    private func rest() {
        let task = background
        background = .invalid
        if task != .invalid { UIApplication.shared.endBackgroundTask(task) }
    }
}

extension WatchRelay: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {}
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }  // another watch took over

    nonisolated func session(_ session: WCSession, didReceiveMessageData data: Data, replyHandler: @escaping (Data) -> Void) {
        Task { @MainActor in replyHandler(WatchCall(packed: data).flatMap { self.reply(to: $0).packed } ?? Data()) }
    }

    /// watchOS brought the recording over by itself, because the wrist went down too early.
    nonisolated func session(_ session: WCSession, didReceive file: WCSessionFile) {
        guard let id = file.metadata?["id"] as? String, let sound = try? Data(contentsOf: file.fileURL) else { return }
        Task { @MainActor in self.take(id, sound) }
    }
}
