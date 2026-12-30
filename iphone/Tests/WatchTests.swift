import XCTest
@testable import ActionButton

/// The iPhone's half of a question from the watch. No watch, no network and no real chat.
final class WatchTests: XCTestCase {
    private let sound = Data((0..<100).map { UInt8($0) })

    private func piece(_ start: Int, _ end: Int) -> WatchCall {
        .piece(id: "q", start: start, total: sound.count, bytes: sound[start..<end])
    }

    /// Asks the way the watch does, until there is something to show.
    @MainActor private func settled(_ relay: WatchRelay, kept: Bool = false) async -> WatchReply {
        for _ in 0..<200 {
            let reply = relay.reply(to: .status(id: "q", kept: kept))
            if reply != .sending && reply != .waiting { return reply }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return .waiting
    }

    @MainActor func testThePiecesReachTheMacAsOneRecording() async {
        let phone = Phone { $0.action == "submit" ? Phone.pending($0) : Phone.done($0) }
        let relay = WatchRelay(courier: phone.courier)
        XCTAssertEqual(relay.reply(to: piece(0, 40)), .send(from: 40))
        XCTAssertEqual(relay.reply(to: piece(60, 100)), .send(from: 40), "a gap is never closed with the wrong bytes")
        XCTAssertEqual(relay.reply(to: piece(0, 40)), .send(from: 40), "the same piece again changes nothing")
        XCTAssertEqual(relay.reply(to: piece(40, 100)), .sending)
        XCTAssertEqual(relay.reply(to: piece(40, 100)), .sending)
        relay.take("q", sound)  // watchOS brings it over a second time
        let reply = await settled(relay)
        XCTAssertEqual(reply, .answer("Yes"))
        XCTAssertEqual(phone.sent.map(\.audio), [sound])
        XCTAssertEqual(relay.reply(to: piece(0, 40)), .answer("Yes"), "a late piece does not start it again")
        XCTAssertEqual(phone.sent.count, 1)
    }

    @MainActor func testAfterTheAppWasClosedTheMacOrTheWatchKnowsMore() async {
        let phone = Phone { Phone.done($0) }
        XCTAssertEqual(WatchRelay(courier: phone.courier).reply(to: .status(id: "q", kept: true)), .send(from: 0))
        XCTAssertTrue(phone.calls.isEmpty)
        let reply = await settled(WatchRelay(courier: phone.courier))
        XCTAssertEqual(reply, .answer("Yes"))
        XCTAssertTrue(phone.sent.isEmpty, "the Mac had it already")
    }

    @MainActor func testTroubleIsPassedOnToTheWatch() async {
        let phone = Phone { _ in throw LinkError.notPaired }
        let relay = WatchRelay(courier: phone.courier)
        _ = relay.reply(to: piece(0, 100))
        guard case .problem(let text) = await settled(relay, kept: true) else { return XCTFail("no problem was reported") }
        XCTAssertTrue(text.hasSuffix("Nothing was sent."), text)
    }

    @MainActor func testAnAnswerAlwaysFitsIntoAMessage() async throws {
        // One dash is enough to make every letter take two bytes.
        for long in [String(repeating: "长", count: 50_000), "–" + String(repeating: "a", count: 39_000)] {
            let phone = Phone { Phone.done($0, long) }
            let reply = await settled(WatchRelay(courier: phone.courier))
            XCTAssertLessThan(try XCTUnwrap(reply.packed).count, 60_000)
            guard case .answer(let text) = reply else { return XCTFail("no answer") }
            XCTAssertTrue(text.hasSuffix("**The rest is in the chat on your Mac.**"))
        }
    }

    @MainActor func testANewQuestionTakesOver() async {
        let phone = Phone { $0.id == "old" ? Phone.pending($0) : Phone.done($0) }
        let relay = WatchRelay(courier: phone.courier)
        XCTAssertEqual(relay.reply(to: .status(id: "old", kept: false)), .waiting)
        XCTAssertEqual(relay.reply(to: piece(0, 100)), .sending)
        let reply = await settled(relay)
        XCTAssertEqual(reply, .answer("Yes"))
        XCTAssertEqual(phone.sent.map(\.audio), [sound])
    }

    @MainActor func testCancelStopsWhatTheMacDoesNotHaveYet() async {
        let phone = Phone { _ in throw LinkError.unreachable }
        let relay = WatchRelay(courier: phone.courier)
        _ = relay.reply(to: piece(0, 100))
        try? await Task.sleep(for: .milliseconds(30))
        _ = relay.reply(to: .cancel(id: "q"))
        let tries = phone.sent.count
        XCTAssertGreaterThan(tries, 0)
        phone.script = { Phone.done($0) }  // the Mac wakes up
        relay.take("q", sound)  // and watchOS still brings the recording over
        try? await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(phone.sent.count, tries, "a cancelled question is never sent")
        _ = relay.reply(to: .piece(id: "next", start: 0, total: 9, bytes: sound[0..<5]))
        _ = relay.reply(to: .cancel(id: "next"))
        relay.take("next", sound)
        try? await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(phone.sent.count, tries)
    }
}
