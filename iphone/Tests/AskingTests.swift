import AVFoundation
import CoreLocation
import XCTest
@testable import ActionButton

/// A Mac that answers from a script. Nothing here uses the network, the microphone or a real chat.
@MainActor final class Phone {
    var calls = [Request]()
    var script: (Request) async throws -> Reply
    let store = UserDefaults(suiteName: UUID().uuidString)!
    private(set) lazy var courier = Courier(pause: .milliseconds(10), giveUp: .milliseconds(200)) { call in
        self.calls.append(call)
        return try await self.script(call)
    }
    private(set) lazy var model = Asker(store: store, courier: courier)
    var sent: [Request] { calls.filter { $0.action == "submit" } }

    init(_ script: @escaping (Request) async throws -> Reply) { self.script = script }

    func ask(_ id: String = "q", fromShortcut: Bool = true) -> Question {
        let question = Question(id: id, fromShortcut: fromShortcut)
        model.begin(question)
        model.submit(question, .submit(id, audio: Data([1, 2, 3]), place: nil, pictures: []))
        return question
    }

    static func pending(_ call: Request) -> Reply { Reply(state: "pending", id: call.id) }
    static func done(_ call: Request, _ text: String = "Yes") -> Reply { Reply(state: "complete", id: call.id, answer: text) }
}

final class SendingTests: XCTestCase {
    @MainActor func testTheAnswerComesBackAndNothingIsLeftBehind() async {
        let phone = Phone { $0.action == "submit" ? Phone.pending($0) : Phone.done($0, "**Yes**") }
        let question = phone.ask()
        await question.waitForEnd()
        XCTAssertEqual(question.outcome, .answer("**Yes**"))
        XCTAssertEqual(phone.calls.map(\.action), ["submit", "status"])
        XCTAssertEqual(phone.calls.last?.waitMs, 12_000)
        XCTAssertNil(phone.calls.last?.audio)
        XCTAssertNil(question.upload)
        XCTAssertNil(phone.model.question)
        XCTAssertFalse(phone.model.busy)
    }

    @MainActor func testALostReplyIsSettledByAskingNotBySendingAgain() async {
        for error in [LinkError.interrupted, .timedOut, .invalid] {
            let phone = Phone { call in
                if call.action == "submit" { throw error }
                XCTAssertNil(call.waitMs)
                return Phone.done(call)
            }
            let question = phone.ask()
            await question.waitForEnd()
            XCTAssertEqual(question.outcome, .answer("Yes"))
            XCTAssertEqual(phone.sent.count, 1)
        }
    }

    @MainActor func testItIsSentAgainOnlyWhenTheMacSurelyDoesNotHaveIt() async {
        var submits = 0
        let phone = Phone { call in
            guard call.action == "submit" else { return Reply(state: "unknown", id: call.id, missing: true) }
            submits += 1
            if submits == 1 { throw LinkError.interrupted }
            return Phone.done(call)
        }
        let question = phone.ask()
        await question.waitForEnd()
        XCTAssertEqual(question.outcome, .answer("Yes"))
        XCTAssertEqual(phone.calls.map(\.action), ["submit", "status", "submit"])
        XCTAssertEqual(phone.sent.map(\.audio), [Data([1, 2, 3]), Data([1, 2, 3])])
        XCTAssertEqual(Set(phone.sent.map(\.id)), ["q"])
    }

    @MainActor func testASlowUploadThatBreaksOffIsAskedAbout() async {
        let phone = Phone { call in
            if call.action == "submit" {
                try await Task.sleep(for: .milliseconds(300))  // longer than this phone's patience of 200
                throw LinkError.interrupted
            }
            return Phone.done(call)
        }
        let question = phone.ask()
        await question.waitForEnd()
        XCTAssertEqual(question.outcome, .answer("Yes"))
        XCTAssertEqual(phone.sent.count, 1)
    }

    @MainActor func testUnsureIsNotMissing() async {
        var asked = 0
        let phone = Phone { call in
            if call.action == "submit" { return Reply(state: "unknown", id: call.id) }
            asked += 1
            return asked < 4 ? Reply(state: "unknown", id: call.id) : Phone.done(call)
        }
        let question = phone.ask()
        await question.waitForEnd()
        XCTAssertEqual(question.outcome, .answer("Yes"))
        XCTAssertEqual(phone.sent.count, 1)
    }

    @MainActor func testItStopsSendingAfterThreeTries() async {
        let phone = Phone { call in
            if call.action == "submit" { throw LinkError.interrupted }
            return Reply(state: "unknown", id: call.id, missing: true)
        }
        let question = phone.ask()
        await question.waitForEnd()
        XCTAssertEqual(question.outcome, .problem(Trouble.unsure.localizedDescription))
        XCTAssertEqual(phone.sent.count, 3)
    }

    @MainActor func testAMacThatIsAsleepForAMomentIsTriedAgain() async {
        var tries = 0
        let phone = Phone { call in
            tries += 1
            if tries < 4 { throw LinkError.unreachable }
            return Phone.done(call)
        }
        let question = phone.ask()
        await question.waitForEnd()
        XCTAssertEqual(question.outcome, .answer("Yes"))
    }

    @MainActor func testAMacThatStaysAwaySaysSoAndSaysNothingWasSent() async throws {
        let phone = Phone { _ in throw LinkError.unreachable }
        let question = phone.ask()
        await question.waitForEnd()
        let text = try XCTUnwrap(question.outcome?.text)
        XCTAssertTrue(text.contains("can't be reached") && text.hasSuffix("Nothing was sent."), text)
    }

    @MainActor func testTheWrongMacAndAnUnpairedOneStopAtOnce() async {
        for error in [LinkError.wrongMac, .notPaired] {
            let phone = Phone { _ in throw error }
            let question = phone.ask()
            await question.waitForEnd()
            XCTAssertEqual(phone.calls.count, 1)
            XCTAssertTrue(question.outcome?.text?.hasSuffix("Nothing was sent.") == true)
        }
    }

    @MainActor func testOnceTheMacHasItADeadNetworkOnlyDelaysTheAnswer() async {
        var polls = 0
        let phone = Phone { call in
            if call.action == "submit" { return Phone.pending(call) }
            polls += 1
            if polls < 5 { throw [LinkError.unreachable, .interrupted, .timedOut][polls % 3] }
            return Phone.done(call)
        }
        let question = phone.ask()
        await question.waitForEnd()
        XCTAssertEqual(question.outcome, .answer("Yes"))
        XCTAssertEqual(phone.sent.count, 1)
    }

    @MainActor func testARefusalIsShown() async {
        let phone = Phone { Reply(state: "rejected", id: $0.id, message: "No such chat") }
        let question = phone.ask()
        await question.waitForEnd()
        XCTAssertEqual(question.outcome, .problem("No such chat"))
    }

    @MainActor func testAReplyToAnotherQuestionIsNeverShown() async {
        var polls = 0
        let phone = Phone { call in
            polls += 1
            return polls < 3 ? Reply(state: "complete", id: "other", answer: "Wrong") : Phone.done(call)
        }
        let question = phone.ask()
        await question.waitForEnd()
        XCTAssertEqual(question.outcome, .answer("Yes"))
        XCTAssertEqual(phone.sent.count, 1)
    }

    @MainActor func testInTheAppTheAnswerOpensThere() async {
        let phone = Phone { Phone.done($0) }
        let question = phone.ask(fromShortcut: false)
        await question.waitForEnd()
        XCTAssertEqual(phone.model.answer?.text, "Yes")
        let other = Phone { Phone.done($0) }
        await other.ask(fromShortcut: true).waitForEnd()
        XCTAssertNil(other.model.answer)
    }

    @MainActor func testChecking() async {
        let phone = Phone { _ in Reply(state: "ready", message: "Daily") }
        await phone.model.check()
        XCTAssertEqual(phone.model.chat, "Daily")
        XCTAssertNil(phone.model.connection)
        phone.script = { _ in throw LinkError.notPaired }
        await phone.ask(fromShortcut: false).waitForEnd()
        await phone.model.check()
        XCTAssertNotNil(phone.model.connection)
        phone.script = { _ in Reply(state: "ready", message: "Daily") }
        await phone.model.check()
        XCTAssertNotNil(phone.model.message, "a check must not wipe out what happened to a question")
        XCTAssertEqual(Asker(store: phone.store).chat, "Daily")
    }

    @MainActor func testWithoutAMacTheMicrophoneStaysOff() async {
        let phone = Phone { Phone.done($0) }
        do { try await phone.model.start(fromShortcut: true); XCTFail("started") } catch { XCTAssertEqual(error as? Trouble, .setup) }
        XCTAssertFalse(phone.model.busy)
    }
}

final class ShortcutTests: XCTestCase {
    @MainActor private func recording(_ phone: Phone, _ id: String = "q") -> Question {
        let question = Question(id: id, fromShortcut: true)
        phone.model.begin(question)
        return question
    }

    @MainActor func testManyShortStepsShareOneQuestion() async {
        let phone = Phone { call in
            if call.action == "submit" { return Phone.pending(call) }
            try await Task.sleep(for: .milliseconds(80))
            return Phone.done(call)
        }
        let run = ShortcutRun()
        let question = recording(phone)
        let ticket = await run.record(question, model: phone.model) {
            phone.model.submit(question, .submit("q", audio: Data([1]), place: nil, pictures: []))
        }
        XCTAssertEqual(ticket, "q")
        var steps = [String]()
        repeat { steps.append(await run.step("q", model: phone.model, slice: .milliseconds(20), unlocked: { true })) } while steps.last == "next"
        XCTAssertGreaterThan(steps.count, 2)
        XCTAssertEqual(steps.last, "ready")
        let other = await run.step("other", model: phone.model)
        XCTAssertEqual(other, "end")
        XCTAssertNil(run.take("other", unlocked: true))
        XCTAssertEqual(run.take("q", unlocked: true)?.text, "Yes")
        XCTAssertNil(run.take("q", unlocked: true))
        XCTAssertEqual(phone.sent.count, 1)
    }

    @MainActor func testCancelAndADismissedCardNeverSend() async {
        let phone = Phone { _ in XCTFail("sent"); return Reply(state: "rejected") }
        let question = recording(phone)
        let ticket = await ShortcutRun().record(question, model: phone.model) { throw CocoaError(.userCancelled) }
        XCTAssertEqual(ticket, "")
        XCTAssertEqual(question.outcome, .nothing)
        XCTAssertFalse(phone.model.busy)
    }

    @MainActor func testCancelInTheAppEndsTheShortcutWithoutAWord() async {
        let phone = Phone { call in
            if call.action == "status" { try await Task.sleep(for: .seconds(5)) }
            return Phone.pending(call)
        }
        let run = ShortcutRun()
        let question = recording(phone)
        _ = await run.record(question, model: phone.model) {
            phone.model.submit(question, .submit("q", audio: Data([1]), place: nil, pictures: []))
        }
        Task { @MainActor in phone.model.abandon(question) }
        let step = await run.step("q", model: phone.model, unlocked: { true })
        XCTAssertEqual(step, "end")
        XCTAssertNil(run.take("q", unlocked: true))
        XCTAssertFalse(phone.model.busy)
    }

    @MainActor func testStoppingTheShortcutTurnsTheMicrophoneOffAtOnce() async throws {
        let phone = Phone { _ in XCTFail("sent"); return Reply(state: "rejected") }
        let question = recording(phone)
        var card: CheckedContinuation<Void, Never>?
        let run = Task { @MainActor in
            await ShortcutRun().record(question, model: phone.model) { await withCheckedContinuation { card = $0 } }
        }
        while card == nil { await Task.yield() }
        run.cancel()
        for _ in 0..<200 where phone.model.recording { await Task.yield() }
        XCTAssertFalse(phone.model.recording)
        card?.resume()
        let ticket = await run.value
        XCTAssertEqual(ticket, "")
    }

    @MainActor func testAnOldCardCannotTouchANewerRecording() async {
        let phone = Phone { _ in XCTFail("sent"); return Reply(state: "rejected") }
        let run = ShortcutRun()
        let old = recording(phone, "old")
        let ticket = await run.record(old, model: phone.model) {
            phone.model.finish("old", send: false)
            _ = self.recording(phone, "new")
        }
        XCTAssertEqual(ticket, "")
        phone.model.finish("old", send: true)
        XCTAssertTrue(phone.model.recording)
        XCTAssertEqual(phone.model.question?.id, "new")
    }

    @MainActor func testAnEmptyRecordingIsExplained() async {
        let phone = Phone { _ in XCTFail("sent"); return Reply(state: "rejected") }
        let run = ShortcutRun()
        let ticket = await run.record(recording(phone), model: phone.model) {}  // nothing was really recorded here
        XCTAssertEqual(ticket, "q")
        let step = await run.step("q", model: phone.model, unlocked: { true })
        XCTAssertEqual(step, "ready")
        XCTAssertEqual(run.take("q", unlocked: true)?.text, Trouble.silence.localizedDescription)
    }

    @MainActor func testAProblemBeforeRecordingIsExplained() async {
        let run = ShortcutRun()
        let phone = Phone { _ in Reply(state: "rejected") }
        let ticket = run.explain("Open the app first.")
        let step = await run.step(ticket, model: phone.model, unlocked: { true })
        XCTAssertEqual(step, "ready")
        XCTAssertEqual(run.take(ticket, unlocked: true)?.text, "Open the app first.")
    }

    @MainActor func testAnAnswerWaitsForTheIPhoneToBeUnlocked() async {
        let phone = Phone { Phone.done($0) }
        let run = ShortcutRun()
        let question = recording(phone)
        _ = await run.record(question, model: phone.model) {
            phone.model.submit(question, .submit("q", audio: Data([1]), place: nil, pictures: []))
            await question.waitForEnd()
        }
        let locked = await run.step("q", model: phone.model, slice: .milliseconds(30), unlocked: { false })
        XCTAssertEqual(locked, "next")
        let unlocked = await run.step("q", model: phone.model, slice: .milliseconds(30), unlocked: { true })
        XCTAssertEqual(unlocked, "ready")
        XCTAssertEqual(run.take("q", unlocked: true)?.text, "Yes")
    }

    @MainActor func testAShortcutThatIOSDropsStopsTheWaiting() async throws {
        let phone = Phone { call in
            if call.action == "submit" { return Phone.pending(call) }
            try await Task.sleep(for: .seconds(2))
            return Phone.done(call)
        }
        let run = ShortcutRun(gap: .milliseconds(60))
        let question = recording(phone)
        _ = await run.record(question, model: phone.model) {
            phone.model.submit(question, .submit("q", audio: Data([1]), place: nil, pictures: []))
        }
        for _ in 0..<6 {  // steps that keep coming keep it alive, for longer than the gap
            let step = await run.step("q", model: phone.model, slice: .milliseconds(20), unlocked: { true })
            XCTAssertEqual(step, "next")
        }
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertNil(phone.model.question)
        XCTAssertNil(run.take("q", unlocked: true))
    }
}

final class MicrophoneTests: XCTestCase {
    private let denied = MicFailure(step: "activate", code: Int(AVAudioSession.ErrorCode.cannotStartPlaying.rawValue))
    private let busy = MicFailure(step: "activate", code: 560557684)
    private let broken = MicFailure(step: "capture", code: AVError.Code.unknown.rawValue, domain: AVFoundationErrorDomain)
    private let file = MicFailure(step: "file", code: -50)

    /// Runs the start with a list of failures and returns the ways it tried.
    @MainActor private func tries(playing: Bool, _ failures: [Error?]) async -> ([MicPath], Error?) {
        var paths = [MicPath]()
        do {
            try await MicStart.run(otherAudio: { playing }) { path in
                paths.append(path)
                if paths.count <= failures.count, let failure = failures[paths.count - 1] { throw failure }
            }
            return (paths, nil)
        } catch { return (paths, error) }
    }

    @MainActor func testAPlayingVideoIsNeverSilenced() async {
        for failures in [[denied, denied], [busy, denied], [broken, broken, denied]] {
            let (paths, error) = await tries(playing: true, failures)
            XCTAssertFalse(paths.contains(.alone))
            XCTAssertNotNil(error)
        }
        let first = await tries(playing: true, [])
        XCTAssertEqual(first.0, [.capture])
        let restarted = await tries(playing: true, [broken])
        XCTAssertEqual(restarted.0, [.capture, .capture])
        let other = await tries(playing: true, [busy])
        XCTAssertEqual(other.0, [.capture, .recorder])
    }

    @MainActor func testAQuietIPhoneMayUseTheMicrophoneAlone() async {
        let quiet = await tries(playing: false, [denied, denied])
        XCTAssertEqual(quiet.0, [.recorder, .recorder, .alone])
        let different = await tries(playing: false, [busy, denied])
        XCTAssertEqual(different.0, [.recorder, .recorder])
        XCTAssertNotNil(different.1)
    }

    @MainActor func testAFullDiskIsNotRetried() async {
        let (paths, error) = await tries(playing: true, [file])
        XCTAssertEqual(paths.count, 1)
        XCTAssertEqual((error as? MicFailure)?.step, "file")
    }
}

final class PictureAndPlaceTests: XCTestCase {
    @MainActor func testPicturesAreMadeSmallEnough() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let big = UIGraphicsImageRenderer(size: CGSize(width: 3000, height: 1500), format: format).image { canvas in
            for x in stride(from: 0, to: 3000, by: 10) {
                UIColor(hue: CGFloat(x) / 3000, saturation: 1, brightness: 1, alpha: 1).setFill()
                canvas.fill(CGRect(x: x, y: 0, width: 10, height: 1500))
            }
        }
        let data = try XCTUnwrap(Picture.jpeg(big, limit: 100_000))
        XCTAssertLessThanOrEqual(data.count, 100_000)
        XCTAssertEqual([UInt8](data.prefix(3)), [0xFF, 0xD8, 0xFF])
    }

    func testOnlyTheTwoMinutesBeforeTheQuestionCount() {
        let asked = Date()
        XCTAssertTrue(RecentPictures.fits(asked.addingTimeInterval(-119), asked: asked))
        XCTAssertFalse(RecentPictures.fits(asked.addingTimeInterval(-121), asked: asked))
        XCTAssertFalse(RecentPictures.fits(asked.addingTimeInterval(1), asked: asked))
    }

    @MainActor func testNothingIsCollectedUntilItIsTurnedOn() {
        let collector = PictureCollector(store: UserDefaults(suiteName: UUID().uuidString)!)
        collector.start(asked: Date())
        XCTAssertEqual(collector.finish(send: true), [])
        XCTAssertNil(PlaceFinder.shared.finish(send: true))
    }

    @MainActor func testAPictureCountsAsSentOnlyOnceTheMacHasIt() async {
        for reachable in [false, true] {
            let store = UserDefaults(suiteName: UUID().uuidString)!
            let model = Asker(store: store, courier: Courier(pause: .milliseconds(10), giveUp: .milliseconds(50)) { call in
                guard reachable else { throw LinkError.unreachable }
                return Reply(state: "complete", id: call.id, answer: "Yes")
            })
            let collector = PictureCollector(store: store)
            collector.add(.init(id: "screenshot", date: Date(), picture: .init(screen: true, bytes: Data([1]))))
            model.collector = collector
            let question = Question(id: "q", fromShortcut: true)
            model.begin(question)
            model.submit(question, .submit("q", audio: Data([1]), place: nil, pictures: collector.finish(send: true)))
            await question.waitForEnd()
            XCTAssertEqual(store.dictionary(forKey: PictureCollector.sentKey)?["screenshot"] != nil, reachable)
        }
    }

    func testOnlyAFreshPlaceCounts() {
        func fix(_ age: TimeInterval, accuracy: Double = 12) -> CLLocation {
            CLLocation(coordinate: .init(latitude: 48.858372, longitude: 2.294481), altitude: 0,
                       horizontalAccuracy: accuracy, verticalAccuracy: 1, timestamp: Date().addingTimeInterval(-age))
        }
        XCTAssertEqual(Place(fix(1))?.latitude, 48.85837)
        XCTAssertNil(Place(fix(30)))
        XCTAssertNil(Place(fix(1, accuracy: -1)))
        XCTAssertNil(Place(fix(1, accuracy: 9000)))
    }

    /// The names mac/service.py and mac/attachments.py expect.
    func testWhatIsSent() throws {
        func json(_ call: Request) throws -> [String: Any] {
            try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(call)) as? [String: Any])
        }
        let full = try json(.submit("q", audio: Data([1, 2]), place: nil, pictures: [Picture(screen: true, bytes: Data([1]))]))
        XCTAssertEqual(Set(full.keys), ["action", "id", "audioBytes", "pictures"])
        XCTAssertEqual(full["audioBytes"] as? Int, 2)
        let picture = (full["pictures"] as? [[String: Any]])?.first
        XCTAssertEqual(picture?["screen"] as? Bool, true)
        XCTAssertEqual(picture?["bytes"] as? String, "AQ==")
        XCTAssertEqual(Set(try json(.submit("q", audio: Data(), place: nil, pictures: [])).keys), ["action", "id", "audioBytes"])
    }
}
