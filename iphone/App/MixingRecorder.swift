import AudioToolbox
import AVFoundation

/// Records while a video or music keeps playing.
///
/// AVAudioRecorder can pause what is playing at the moment it starts. A capture session that is
/// told to mix before the microphone is attached does not. The file and the samples share one queue.
final class MixingRecorder: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    let url: URL
    private let queue = DispatchQueue(label: "microphone", qos: .userInitiated)
    private let capture = AVCaptureSession()
    private let output = AVCaptureAudioDataOutput()
    private var file: AudioFile?
    private var seconds = 0.0
    private var level = 0.0
    private var heard = ContinuousClock.now
    private var failure: MicFailure?
    private var closed = false
    private var observer: NSObjectProtocol?

    init(url: URL) { self.url = url }

    /// Returns once sound is really arriving.
    func start() async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    try self.prepare()
                    self.capture.startRunning()
                    done.resume()
                } catch { done.resume(throwing: error) }
            }
        }
        for _ in 0..<75 {
            try Task.checkCancellation()
            let (started, failure) = queue.sync { (seconds > 0, self.failure) }
            if let failure { throw failure }
            if started { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw MicFailure(step: "no sound", code: 3, domain: MicFailure.ours)
    }

    private func prepare() throws {
        guard let device = AVCaptureDevice.default(for: .audio) else {
            throw MicFailure(step: "device", code: 4, domain: MicFailure.ours)
        }
        let input = try AVCaptureDeviceInput(device: device)
        capture.beginConfiguration()
        defer { capture.commitConfiguration() }
        capture.usesApplicationAudioSession = true
        capture.automaticallyConfiguresApplicationAudioSession = true
        capture.configuresApplicationAudioSessionToMixWithOthers = true
        guard capture.canAddInput(input), capture.canAddOutput(output) else {
            throw MicFailure(step: "capture", code: 5, domain: MicFailure.ours)
        }
        output.setSampleBufferDelegate(self, queue: queue)
        capture.addInput(input)
        capture.addOutput(output)
        observer = NotificationCenter.default.addObserver(forName: AVCaptureSession.runtimeErrorNotification,
                                                          object: capture, queue: nil) { [weak self] notification in
            guard let error = notification.userInfo?[AVCaptureSessionErrorKey] as? NSError else { return }
            self?.queue.async { [weak self] in
                guard let self, !self.closed, self.failure == nil else { return }
                self.failure = MicFailure(step: "capture", code: error.code, domain: error.domain)
            }
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard !closed, failure == nil, buffer.isValid, buffer.dataReadiness == .ready, buffer.numSamples > 0,
              let format = buffer.formatDescription?.audioStreamBasicDescription, format.mSampleRate > 0 else { return }
        do {
            if file == nil { file = try AudioFile(url: url, input: format) }
            try buffer.withAudioBufferList { list, _ in
                try file?.append(list.unsafeMutablePointer, frames: UInt32(buffer.numSamples))
            }
            seconds += Double(buffer.numSamples) / format.mSampleRate
            heard = .now
            level = Recorder.level(connection.audioChannels.first?.averagePowerLevel ?? -57)
        } catch let error as MicFailure {
            failure = error
        } catch {
            failure = MicFailure(step: "read", code: (error as NSError).code, domain: (error as NSError).domain)
        }
    }

    /// How loud it is right now, or nil once no more sound arrives.
    var pulse: Double? {
        queue.sync { failure == nil && heard.duration(to: .now) < .seconds(2) ? level : nil }
    }

    /// Finishes the file. Returns false if it cannot be trusted.
    func close() -> Bool {
        queue.sync {
            guard !closed else { return true }
            closed = true
            if let observer { NotificationCenter.default.removeObserver(observer) }
            output.setSampleBufferDelegate(nil, queue: nil)
            if capture.isRunning { capture.stopRunning() }
            // Let go of the microphone before the app gives up its audio session.
            capture.beginConfiguration()
            capture.outputs.forEach(capture.removeOutput)
            capture.inputs.forEach(capture.removeInput)
            capture.commitConfiguration()
            let status = file?.close() ?? noErr
            file = nil
            return failure == nil && status == noErr
        }
    }
}

/// Writes 24 kHz mono AAC, the same format AVAudioRecorder is asked for.
private final class AudioFile {
    private var file: ExtAudioFileRef?

    init(url: URL, input: AudioStreamBasicDescription) throws {
        var aac = AudioStreamBasicDescription()
        aac.mSampleRate = 24000
        aac.mFormatID = kAudioFormatMPEG4AAC
        aac.mChannelsPerFrame = 1
        var size = UInt32(MemoryLayout.size(ofValue: aac))
        try check(AudioFormatGetProperty(kAudioFormatProperty_FormatInfo, 0, nil, &size, &aac))
        try check(ExtAudioFileCreateWithURL(url as CFURL, kAudioFileM4AType, &aac, nil,
                                            AudioFileFlags.eraseFile.rawValue, &file))
        guard let file else { throw MicFailure(step: "file", code: Int(kAudio_ParamError)) }
        var source = input
        try check(ExtAudioFileSetProperty(file, kExtAudioFileProperty_ClientDataFormat, size, &source))
        var encoder: AudioConverterRef?
        size = UInt32(MemoryLayout.size(ofValue: encoder))
        try check(ExtAudioFileGetProperty(file, kExtAudioFileProperty_AudioConverter, &size, &encoder))
        if let encoder {
            var bitRate: UInt32 = 64000
            try check(AudioConverterSetProperty(encoder, kAudioConverterEncodeBitRate, 4, &bitRate))
            var config: UnsafeRawPointer?
            try check(ExtAudioFileSetProperty(file, kExtAudioFileProperty_ConverterConfig,
                                              UInt32(MemoryLayout.size(ofValue: config)), &config))
        }
    }

    deinit { _ = close() }

    func append(_ list: UnsafePointer<AudioBufferList>, frames: UInt32) throws {
        guard let file else { throw MicFailure(step: "file", code: Int(kAudio_ParamError)) }
        try check(ExtAudioFileWrite(file, frames, list))
    }

    func close() -> OSStatus {
        guard let file else { return noErr }
        self.file = nil
        return ExtAudioFileDispose(file)
    }

    private func check(_ status: OSStatus) throws {
        if status != noErr { throw MicFailure(step: "file", code: Int(status)) }
    }
}
