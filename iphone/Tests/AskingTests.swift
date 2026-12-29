import AVFoundation
import CoreLocation
import Link
import XCTest
@testable import ActionButton

/// A Mac that answers from a script. Nothing here uses the network, the microphone or a real chat.
@MainActor private final class Phone {
    var calls = [Request]()
    var script: (Request) async throws -> Reply
    let store = UserDefaults(suiteName: UUID().uuidString)!
    private(set) lazy var model = VoiceModel(store: store, pause: .milliseconds(10), giveUp: .milliseconds(200)) { call in
        self.calls.append(call)
        return try await self.script(call)
    }
    var sent: [Request] { calls.filter { $0.action == "submit" } }

    init(_ script: @escaping (Request) async throws -> Reply) { self.script = script }

    func ask(_ id: String = "q", fromShortcut: Bool = true) -> Turn {
        let turn = Turn(id: id, fromShortcut: fromShortcut)
        model.begin(turn)
        model.submit(turn, .submit(id, audio: Data([1, 2, 3]), place: nil, pictures: []))
        return turn
    }

    static func pending(_ call: Request) -> Reply { Reply(state: "pending", id: call.id) }
    static func done(_ call: Request, _ text: String = "Yes") -> Reply { Reply(state: "complete", id: call.id, answer: text) }
}

final class SendingTests: XCTestCase {
    @MainActor func testTheAnswerComesBackAndNothingIsLeftBehind() async {
        let phone = Phone { $0.action == "submit" ? Phone.pending($0) : Phone.done($0, "**Yes**") }
        let turn = phone.ask()
        await turn.waitForEnd()
        XCTAssertEqual(turn.outcome, .answer("**Yes**"))
        XCTAssertEqual(phone.calls.map(\.action), ["submit", "status"])
        XCTAssertEqual(phone.calls.last?.waitMs, 12_000)
        XCTAssertNil(phone.calls.last?.audio)
        XCTAssertNil(turn.upload)
        XCTAssertNil(phone.model.turn)
        XCTAssertFalse(phone.model.busy)
    }

    @MainActor func testALostReplyIsSettledByAskingNotBySendingAgain() async {
        for error in [LinkError.interrupted, .timedOut, .invalid] {
            let phone = Phone { call in
                if call.action == "submit" { throw error }
                XCTAssertNil(call.waitMs)
                return Phone.done(call)
            }
            let turn = phone.ask()
            await turn.waitForEnd()
            XCTAssertEqual(turn.outcome, .answer("Yes"))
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
        let turn = phone.ask()
        await turn.waitForEnd()
        XCTAssertEqual(turn.outcome, .answer("Yes"))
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
        let turn = phone.ask()
        await turn.waitForEnd()
        XCTAssertEqual(turn.outcome, .answer("Yes"))
        XCTAssertEqual(phone.sent.count, 1)
    }

    @MainActor func testUnsureIsNotMissing() async {
        var asked = 0
        let phone = Phone { call in
            if call.action == "submit" { return Reply(state: "unknown", id: call.id) }
            asked += 1
            return asked < 4 ? Reply(state: "unknown", id: call.id) : Phone.done(call)
        }
        let turn = phone.ask()
        await turn.waitForEnd()
        XCTAssertEqual(turn.outcome, .answer("Yes"))
        XCTAssertEqual(phone.sent.count, 1)
    }

    @MainActor func testItStopsSendingAfterThreeTries() async {
        let phone = Phone { call in
            if call.action == "submit" { throw LinkError.interrupted }
            return Reply(state: "unknown", id: call.id, missing: true)
        }
        let turn = phone.ask()
        await turn.waitForEnd()
        XCTAssertEqual(turn.outcome, .problem(Trouble.unsure.localizedDescription))
        XCTAssertEqual(phone.sent.count, 3)
    }

    @MainActor func testAMacThatIsAsleepForAMomentIsTriedAgain() async {
        var tries = 0
        let phone = Phone { call in
            tries += 1
            if tries < 4 { throw LinkError.unreachable }
            return Phone.done(call)
        }
        let turn = phone.ask()
        await turn.waitForEnd()
        XCTAssertEqual(turn.outcome, .answer("Yes"))
    }

    @MainActor func testAMacThatStaysAwaySaysSoAndSaysNothingWasSent() async throws {
        let phone = Phone { _ in throw LinkError.unreachable }
        let turn = phone.ask()
        await turn.waitForEnd()
        let text = try XCTUnwrap(turn.outcome?.text)
        XCTAssertTrue(text.contains("can't be reached") && text.hasSuffix("Nothing was sent."), text)
    }

    @MainActor func testTheWrongMacAndAnUnpairedOneStopAtOnce() async {
        for error in [LinkError.wrongMac, .notPaired] {
            let phone = Phone { _ in throw error }
            let turn = phone.ask()
            await turn.waitForEnd()
            XCTAssertEqual(phone.calls.count, 1)
            XCTAssertTrue(turn.outcome?.text?.hasSuffix("Nothing was sent.") == true)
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
        let turn = phone.ask()
        await turn.waitForEnd()
        XCTAssertEqual(turn.outcome, .answer("Yes"))
        XCTAssertEqual(phone.sent.count, 1)
    }

    @MainActor func testARefusalIsShown() async {
        let phone = Phone { Reply(state: "rejected", id: $0.id, message: "No such chat") }
        let turn = phone.ask()
        await turn.waitForEnd()
        XCTAssertEqual(turn.outcome, .problem("No such chat"))
    }

    @MainActor func testAReplyToAnotherQuestionIsNeverShown() async {
        var polls = 0
        let phone = Phone { call in
            polls += 1
            return polls < 3 ? Reply(state: "complete", id: "other", answer: "Wrong") : Phone.done(call)
        }
        let turn = phone.ask()
        await turn.waitForEnd()
        XCTAssertEqual(turn.outcome, .answer("Yes"))
        XCTAssertEqual(phone.sent.count, 1)
    }

    @MainActor func testInTheAppTheAnswerOpensThere() async {
        let phone = Phone { Phone.done($0) }
        let turn = phone.ask(fromShortcut: false)
        await turn.waitForEnd()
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
        XCTAssertEqual(VoiceModel(store: phone.store).chat, "Daily")
    }

    @MainActor func testWithoutAMacTheMicrophoneStaysOff() async {
        let phone = Phone { Phone.done($0) }
        do { try await phone.model.start(fromShortcut: true); XCTFail("started") } catch { XCTAssertEqual(error as? Trouble, .setup) }
        XCTAssertFalse(phone.model.busy)
    }
}

final class ShortcutTests: XCTestCase {
    @MainActor private func recording(_ phone: Phone, _ id: String = "q") -> Turn {
        let turn = Turn(id: id, fromShortcut: true)
        phone.model.begin(turn)
        return turn
    }

    @MainActor func testManyShortStepsShareOneQuestion() async {
        let phone = Phone { call in
            if call.action == "submit" { return Phone.pending(call) }
            try await Task.sleep(for: .milliseconds(80))
            return Phone.done(call)
        }
        let run = ShortcutRun()
        let turn = recording(phone)
        let ticket = await run.record(turn, model: phone.model) {
            phone.model.submit(turn, .submit("q", audio: Data([1]), place: nil, pictures: []))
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
        let turn = recording(phone)
        let ticket = await ShortcutRun().record(turn, model: phone.model) { throw CocoaError(.userCancelled) }
        XCTAssertEqual(ticket, "")
        XCTAssertEqual(turn.outcome, .nothing)
        XCTAssertFalse(phone.model.busy)
    }

    @MainActor func testStoppingTheShortcutTurnsTheMicrophoneOffAtOnce() async throws {
        let phone = Phone { _ in XCTFail("sent"); return Reply(state: "rejected") }
        let turn = recording(phone)
        var card: CheckedContinuation<Void, Never>?
        let run = Task { @MainActor in
            await ShortcutRun().record(turn, model: phone.model) { await withCheckedContinuation { card = $0 } }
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
        XCTAssertEqual(phone.model.turn?.id, "new")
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
        let turn = recording(phone)
        _ = await run.record(turn, model: phone.model) {
            phone.model.submit(turn, .submit("q", audio: Data([1]), place: nil, pictures: []))
            await turn.waitForEnd()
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
        let turn = recording(phone)
        _ = await run.record(turn, model: phone.model) {
            phone.model.submit(turn, .submit("q", audio: Data([1]), place: nil, pictures: []))
        }
        for _ in 0..<6 {  // steps that keep coming keep it alive, for longer than the gap
            let step = await run.step("q", model: phone.model, slice: .milliseconds(20), unlocked: { true })
            XCTAssertEqual(step, "next")
        }
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertNil(phone.model.turn)
        XCTAssertNil(run.take("q", unlocked: true))
    }

    @MainActor func testTheSameTicketGoesOnAfterIOSClosedTheApp() async {
        let first = Phone { call in
            if call.action == "status" { try await Task.sleep(for: .seconds(60)) }
            return Phone.pending(call)
        }
        _ = first.ask("mine")
        for _ in 0..<100 where first.calls.isEmpty { await Task.yield() }
        var calls = [Request]()
        let model = VoiceModel(store: first.store, pause: .milliseconds(10)) { calls.append($0); return Phone.done($0) }
        let run = ShortcutRun()
        let wrong = await run.step("other", model: model, unlocked: { true })
        XCTAssertEqual(wrong, "end")
        let step = await run.step("mine", model: model, unlocked: { true })
        XCTAssertEqual(step, "ready")
        XCTAssertEqual(run.take("mine", unlocked: true)?.text, "Yes")
        XCTAssertEqual(calls.map(\.action), ["status"])
        let again = await run.step("mine", model: model, unlocked: { true })
        XCTAssertEqual(again, "end")
    }
}

final class MicrophoneTests: XCTestCase {
    private let denied = MicFailure(step: "activate", code: Int(AVAudioSession.ErrorCode.cannotStartPlaying.rawValue))
    private let busy = MicFailure(step: "activate", code: 560557684)
    private let broken = MicFailure(step: "capture", code: AVError.Code.unknown.rawValue, domain: AVFoundationErrorDomain)
    private let file = MicFailure(step: "file", code: -50)

    /// Runs the start with a list of failures and returns the ways it tried.
    @MainActor private func tries(playing: Bool, _ failures: [Error?], retry: (() async throws -> Void)? = nil) async -> ([MicPath], Error?) {
        var paths = [MicPath]()
        do {
            try await MicStart.run(otherAudio: { playing }, retry: retry) { path in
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

    @MainActor func testTryAgainIsThePersonsDecision() async {
        let yes = await tries(playing: false, [busy, busy], retry: {})
        XCTAssertEqual(yes.0, [.recorder, .recorder, .recorder])
        XCTAssertNil(yes.1)
        let no = await tries(playing: false, [busy, busy], retry: { throw CocoaError(.userCancelled) })
        XCTAssertEqual(no.0.count, 2)
        XCTAssertTrue(no.1 is CancellationError)
    }

    @MainActor func testAFullDiskIsNotRetried() async {
        let (paths, error) = await tries(playing: true, [file], retry: { XCTFail("asked") })
        XCTAssertEqual(paths.count, 1)
        XCTAssertEqual((error as? MicFailure)?.step, "file")
    }
}
