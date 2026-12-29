import AVFoundation

/// Why the microphone did not start or stopped. Only a step and a number, so it is safe to show.
struct MicFailure: Error {
    static let ours = "Recorder"
    let step: String
    let code: Int
    var domain = NSOSStatusErrorDomain

    /// The capture engine sometimes refuses to start while something plays, and starts on the next try.
    var worthRestarting: Bool {
        (step == "capture" && domain == AVFoundationErrorDomain && code == AVError.Code.unknown.rawValue)
            || (step == "no sound" && domain == Self.ours)
    }
    var playbackDenied: Bool {
        step == "activate" && code == Int(AVAudioSession.ErrorCode.cannotStartPlaying.rawValue)
    }
}

/// The ways to open the microphone. The first two let other sound keep playing.
enum MicPath {
    /// AVAudioRecorder, mixed with whatever else plays.
    case recorder
    /// A capture session. Used while the iPhone's own speaker is playing, because it does not pause it.
    case capture
    /// The microphone alone. It would silence other apps, so it is only for a quiet iPhone.
    case alone
}

/// Tries those ways in order. It opens the microphone and nothing else: it never sends and never records twice.
@MainActor enum MicStart {
    /// `retry` asks the person whether to try again, and throws if they would rather not.
    static func run(otherAudio: () -> Bool, retry: (() async throws -> Void)?,
                    attempt: (MicPath) async throws -> Void) async throws {
        while true {
            do { return try await once(otherAudio: otherAudio, attempt: attempt) }
            catch let failure as MicFailure {
                guard failure.step != "file", let retry else { throw failure }
                try Task.checkCancellation()
                do { try await retry() } catch { throw CancellationError() }
            }
        }
    }

    private static func once(otherAudio: () -> Bool, attempt: (MicPath) async throws -> Void) async throws {
        try Task.checkCancellation()
        let playing = otherAudio()
        do {
            try await attempt(playing ? .capture : .recorder)
        } catch let first as MicFailure where first.step != "file" {
            try await Task.sleep(for: .milliseconds(300))
            if playing && first.worthRestarting && otherAudio() {
                do { return try await attempt(.capture) }
                catch let second as MicFailure where second.step != "file" { try Task.checkCancellation() }
            }
            do {
                try await attempt(.recorder)
            } catch let second as MicFailure where first.playbackDenied && second.playbackDenied && !playing && !otherAudio() {
                try Task.checkCancellation()
                try await attempt(.alone)
            }
        }
    }
}

/// Records until it is told to stop. There is no silence detection and no time limit.
@MainActor final class Recorder: NSObject, AVAudioRecorderDelegate {
    private var recorder: AVAudioRecorder?
    private var mixed: MixingRecorder?
    private var meter: Task<Void, Never>?
    private var interruption: NSObjectProtocol?
    private var lost: (() -> Void)?
    private var active = false
    private let session = AVAudioSession.sharedInstance()
    static let file = FileManager.default.temporaryDirectory.appending(path: "question.m4a")

    var otherAudio: Bool { session.isOtherAudioPlaying || session.secondaryAudioShouldBeSilencedHint }

    /// From decibels to 0...1 for the animation.
    nonisolated static func level(_ decibels: Float) -> Double { Double(min(1, max(0, (decibels + 57) / 45))) }

    /// `lost` runs if the recording breaks off, for example because of a phone call.
    func begin(_ path: MicPath, level: @escaping (Double) -> Void, lost: @escaping () -> Void) async throws {
        self.lost = lost
        let url = Self.file
        var step = "configure"
        do {
            // Whatever is playing stays where it is. Left alone, iOS would move it to the earpiece.
            let outputs = path != .alone && otherAudio ? session.currentRoute.outputs.map(\.portType) : []
            let speaker = outputs == [.builtInSpeaker]
            var options: AVAudioSession.CategoryOptions = path == .alone ? [] : [.mixWithOthers]
            if speaker { options.insert(.defaultToSpeaker) }
            if outputs.contains(.bluetoothA2DP) { options.insert(.allowBluetoothA2DP) }
            if outputs.contains(.airPlay) { options.insert(.allowAirPlay) }
            try session.setCategory(path == .alone ? .record : .playAndRecord, mode: .default, options: options)
            if path == .capture && speaker {
                let input = MixingRecorder(url: url)
                mixed = input
                active = true
                step = "capture"
                try await input.start()
                try Task.checkCancellation()
                watch(level) { [weak input] in input?.pulse }
            } else {
                step = "activate"
                try session.setActive(true)
                active = true
                step = "file"
                let recorder = try AVAudioRecorder(url: url, settings: [
                    AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 24000,
                    AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 64000])
                self.recorder = recorder
                recorder.isMeteringEnabled = true
                recorder.delegate = self
                step = "start"
                guard recorder.record(), recorder.isRecording else { throw MicFailure(step: step, code: 1, domain: MicFailure.ours) }
                watch(level) { [weak recorder] in
                    guard let recorder, recorder.isRecording else { return nil }
                    recorder.updateMeters()
                    return Self.level(recorder.averagePower(forChannel: 0))
                }
            }
        } catch {
            _ = stop()
            try? FileManager.default.removeItem(at: url)
            if error is CancellationError || error is MicFailure { throw error }
            throw MicFailure(step: step, code: (error as NSError).code, domain: (error as NSError).domain)
        }
        interruption = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification,
                                                              object: session, queue: .main) { [weak self] notice in
            guard let raw = notice.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: raw) == .began else { return }
            Task { @MainActor in self?.lost?() }
        }
    }

    /// Follows the recording. `pulse` returns nil once it has died.
    private func watch(_ level: @escaping (Double) -> Void, pulse: @escaping @MainActor () -> Double?) {
        meter = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(60)) } catch { return }
                guard let self else { return }
                guard let now = pulse() else { self.lost?(); return }
                level(now)
            }
        }
    }

    /// Stops and returns the recording, or nil if there is none worth sending. The file is always deleted.
    func stop() -> Data? {
        meter?.cancel()
        meter = nil
        lost = nil
        if let interruption { NotificationCenter.default.removeObserver(interruption) }
        interruption = nil
        let recorder = self.recorder, mixed = self.mixed
        self.recorder = nil
        self.mixed = nil
        recorder?.delegate = nil
        recorder?.stop()
        let intact = mixed?.close() ?? true
        if active {
            active = false
            if mixed != nil {
                // Nothing was paused, so there is nobody to tell. Leave the recording category behind.
                if (try? session.setActive(false)) != nil { try? session.setCategory(.ambient, mode: .default) }
            } else {
                try? session.setActive(false, options: .notifyOthersOnDeactivation)
            }
        }
        guard let url = recorder?.url ?? mixed?.url else { return nil }
        defer { try? FileManager.default.removeItem(at: url) }
        return intact ? try? Data(contentsOf: url, options: .alwaysMapped) : nil
    }

    nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        Task { @MainActor in
            if self.recorder === recorder { self.lost?() }
        }
    }
}
