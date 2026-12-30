import AVFoundation
import SwiftUI
import UserNotifications
import WatchConnectivity
import WatchKit

/// Records a question on the watch, hands it to the iPhone, and waits for the answer. There is one question at a time.
@MainActor final class WatchAsker: NSObject, ObservableObject {
    enum Stage: Equatable { case idle, recording(since: Date), sending, waiting, settled(WatchReply) }

    static let shared = WatchAsker()
    @Published private(set) var stage = Stage.idle
    @Published private(set) var level = 0.0
    /// The iPhone does not answer.
    @Published private(set) var away = false
    /// Why there is no recording.
    @Published var message: String?
    var active = false {
        didSet {
            // With the wrist down, watchOS soon puts the app to sleep. It carries the recording over by itself.
            if active { follow() } else { handOver() }
        }
    }

    private var recorder: AVAudioRecorder?
    private var meter: Task<Void, Never>?
    private var following: Task<Void, Never>?
    private var from = 0
    private let store = UserDefaults.standard
    private let clip = URL.applicationSupportDirectory.appending(path: "question.m4a")
    private var phone: WCSession { .default }
    private var kept: Bool { FileManager.default.fileExists(atPath: clip.path) }
    /// The question on its way. It is written down, because watchOS may close the app at any time.
    private var id: String? {
        get { store.string(forKey: "id") }
        set { store.set(newValue, forKey: "id") }
    }

    func start() {
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        rest()
        // watchOS closed the app in the middle of a recording. Half a question is never sent.
        if stage != .sending { try? FileManager.default.removeItem(at: clip) }
        phone.delegate = self
        phone.activate()
        UNUserNotificationCenter.current().delegate = self
    }

    /// Shows what there is to show while nothing records: the last answer, a question on its way, or neither.
    private func rest() {
        if let reply = store.data(forKey: "reply").flatMap(WatchReply.init(packed:)) {
            stage = .settled(reply)
        } else {
            stage = id == nil ? .idle : kept ? .sending : .waiting
        }
    }

    // Recording ----------------------------------------------------------------------------------

    func record() {
        switch stage {
        case .idle, .settled: Task { await openMicrophone() }
        default: break
        }
    }

    private func openMicrophone() async {
        guard await AVAudioApplication.requestRecordPermission() else {
            message = String(localized: "Allow the microphone for Action Button in the watch's Settings.")
            return
        }
        // The button on the watch face can be faster than the app.
        for _ in 0..<80 where !active { try? await Task.sleep(for: .milliseconds(25)) }
        guard active, recorder == nil else { return }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.record)
            try session.setActive(true)
            let recorder = try AVAudioRecorder(url: clip, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 24000,
                AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 48000])
            recorder.isMeteringEnabled = true
            guard recorder.record() else { throw CocoaError(.fileWriteUnknown) }
            self.recorder = recorder
        } catch {
            message = String(localized: "The microphone did not start. Try again.")
            return
        }
        stage = .recording(since: .now)
        meter = Task {
            while !Task.isCancelled, let recorder {
                // A call or another app took the microphone. Half a question is never sent.
                guard recorder.isRecording else {
                    finish(send: false)
                    message = String(localized: "The recording broke off, so nothing was sent.")
                    return
                }
                recorder.updateMeters()
                level = Double(min(1, max(0, (recorder.averagePower(forChannel: 0) + 50) / 40)))
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    /// Only the person's own tap or double tap calls this with `send: true`.
    func finish(send: Bool) {
        guard let recorder else { return }
        self.recorder = nil
        meter?.cancel()
        let long = recorder.currentTime >= 0.2
        recorder.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        guard send, long else {
            if send { message = String(localized: "Nothing was recorded, so nothing was sent.") }
            try? FileManager.default.removeItem(at: clip)
            return rest()
        }
        forget()
        id = UUID().uuidString.lowercased()
        stage = .sending
        WKInterfaceDevice.current().play(.click)
        follow()
        Task { try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) }
    }

    /// Back to the start. What the Mac already has stays in the chat.
    func close() {
        if stage == .sending, let id { Task { await call(.cancel(id: id)) } }
        letGo()
        forget()
        rest()
    }

    private func forget() {
        following?.cancel()
        following = nil
        from = 0
        away = false
        id = nil
        store.removeObject(forKey: "reply")
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    }

    // The iPhone ---------------------------------------------------------------------------------

    /// Calls the iPhone until the question is settled. Each call wakes the app there, even while the iPhone is locked.
    private func follow() {
        guard active, following == nil, stage == .sending || stage == .waiting, let id else { return }
        following = Task {
            var misses = 0
            while stage == .sending || stage == .waiting {
                let reply = await call(next(for: id))
                guard !Task.isCancelled else { return }
                misses = reply == nil ? misses + 1 : 0
                away = misses > 1
                if let reply { take(reply, for: id) } else { handOver() }
                if case .send = reply { continue }
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
            }
            following = nil
        }
    }

    private func next(for id: String) -> WatchCall {
        guard stage == .sending, let sound = try? Data(contentsOf: clip, options: .alwaysMapped), from < sound.count
        else { return .status(id: id, kept: kept) }
        return .piece(id: id, start: from, total: sound.count, bytes: sound[from..<min(sound.count, from + WatchCall.limit)])
    }

    @discardableResult private func call(_ message: WatchCall) async -> WatchReply? {
        guard phone.activationState == .activated, phone.isReachable, let data = message.packed else { return nil }
        let (replies, end) = AsyncStream.makeStream(of: WatchReply?.self)
        phone.sendMessageData(data) { end.yield(WatchReply(packed: $0)); end.finish() } errorHandler: { _ in end.finish() }
        // WatchConnectivity sometimes stays silent. Then this call counts as failed.
        let alarm = Task {
            try? await Task.sleep(for: .seconds(12))
            end.finish()
        }
        defer { alarm.cancel() }
        for await reply in replies { return reply }
        return nil
    }

    /// Late and repeated replies are harmless: only the open question counts, and it is settled once.
    private func take(_ reply: WatchReply, for id: String) {
        guard id == self.id, stage == .sending || stage == .waiting else { return }
        switch reply {
        case .send(let next):
            from = next
            if !kept { settle(.problem(String(localized: "The connection broke off while sending. Look in the chat on your Mac before you ask again."))) }
        case .sending: from = .max
        case .waiting:
            stage = .waiting
            letGo()
        case .answer, .problem: settle(reply)
        }
    }

    /// Nobody needs the recording any more.
    private func letGo() {
        phone.outstandingFileTransfers.forEach { $0.cancel() }
        try? FileManager.default.removeItem(at: clip)
    }

    private func settle(_ reply: WatchReply) {
        letGo()
        store.set(reply.packed, forKey: "reply")
        stage = .settled(reply)
        guard !active else { return WKInterfaceDevice.current().play(.success) }
        let note = UNMutableNotificationContent()
        note.title = String(localized: "Answer")
        if case .answer(let text) = reply, case .prose(let start)? = AnswerBlock.parse(text).first {
            note.body = String(AnswerBody.formatted(start).characters.prefix(200))
        }
        if case .problem(let text) = reply { note.body = text }
        note.sound = .default
        UNUserNotificationCenter.current().add(.init(identifier: "answer", content: note, trigger: nil))
    }

    private func handOver() {
        guard stage == .sending, let id, kept, phone.activationState == .activated, phone.outstandingFileTransfers.isEmpty else { return }
        phone.transferFile(clip, metadata: ["id": id])
    }

    /// watchOS woke the app because the iPhone sent something. Stay until it has been handled.
    func takeWhatArrived() async {
        repeat { try? await Task.sleep(for: .milliseconds(300)) }
        while (phone.activationState != .activated || phone.hasContentPending) && !Task.isCancelled
    }
}

extension WatchAsker: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.follow() }
    }

    /// The answer, for a watch that was asleep when it came.
    nonisolated func session(_ session: WCSession, didReceiveApplicationContext last: [String: Any]) {
        guard let id = last["id"] as? String, let data = last["reply"] as? Data, let reply = WatchReply(packed: data) else { return }
        Task { @MainActor in self.take(reply, for: id) }
    }
}

extension WatchAsker: UNUserNotificationCenterDelegate {
    /// With the wrist down the app can still be in front. The answer is on its screen already, so only tap the wrist.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.sound] }
}
