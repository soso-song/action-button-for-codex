import CoreLocation
import Link
import SwiftUI
import XCTest
@testable import ActionButton

final class AnswerTests: XCTestCase {
    private let tree = "app\n├── one\n├── two\n│   └── deep\n└── three"

    func testCodeTreesAndText() {
        XCTAssertEqual(AnswerBlock.parse("Files\n\n```text\n\(tree)\n```\n\nEnd"), [.prose("Files"), .literal(tree), .prose("End")])
        XCTAssertEqual(AnswerBlock.parse("Files\n\n" + tree + "\nEnd"), [.prose("Files"), .literal(tree), .prose("End")])
        XCTAssertEqual(AnswerBlock.parse("Open\r\n```txt\r\n  one\r\nlast"), [.prose("Open"), .literal("  one\nlast")])
        XCTAssertEqual(AnswerBlock.parse("````md\na | b\n---|---\n```\n````"), [.literal("a | b\n---|---\n```")])
    }

    func testTables() {
        XCTAssertEqual(AnswerBlock.parse("| One | Two | Three |\n|:--|---|--:|\n| x\\|y | | up<br />down |\nEnd"),
                       [.table(headers: ["One", "Two", "Three"], rows: [["x|y", "—", "up\ndown"]]), .prose("End")])
        XCTAssertEqual(AnswerBlock.parse("a|b\n--|--\n1|2\n1|2"), [.table(headers: ["a", "b"], rows: [["1", "2"], ["1", "2"]])])
    }

    func testOrdinaryPipesStayText() {
        for text in ["echo a | cat", "A | B\n--- | ---\n1|2|3", "a|b\n--|--", "A | B\n--- | word\n1|2", "a `b|c` d"] {
            XCTAssertEqual(AnswerBlock.parse(text), [.prose(text)])
        }
    }

    func testMarkdownIsShownAndNeverSwallowed() {
        XCTAssertEqual(String(AnswerBody.formatted("**Yes**\nsecond line").characters), "Yes\nsecond line")
        XCTAssertEqual(String(AnswerNight.tree(tree).characters), tree)
        XCTAssertFalse(AnswerBody.formatted("[]()").characters.isEmpty)
    }

    @MainActor func testAVeryLongAnswerStaysBelowWhatIOSCanShow() throws {
        for (lines, height) in [(3, CGFloat(0)...200), (400, 2400...2700)] {
            let text = (0..<lines).map { "Line \($0) of the answer, with **bold** text" }.joined(separator: "\n\n")
            let renderer = ImageRenderer(content: AnswerCard(answer: Answer(id: "a", text: text)).environment(\.colorScheme, .dark))
            renderer.proposedSize = ProposedViewSize(width: 386, height: nil)
            XCTAssertTrue(height.contains(try XCTUnwrap(renderer.uiImage).size.height), "\(lines) lines")
        }
    }

    @MainActor func testTheCardFitsNarrowScreensAndLargeText() throws {
        let text = "**Files**\n\n" + tree + "\n\nPriority | Name | What it means\n---|---|---\nHigh | workflow-from-chats | A long description that has to wrap instead of running off the screen."
        for scheme in [ColorScheme.dark, .light] {
            for size in [DynamicTypeSize.large, .accessibility2] {
                for width in [CGFloat(280), 386] {
                    let card = AnswerCard(answer: Answer(id: "a", text: text)).environment(\.colorScheme, scheme).environment(\.dynamicTypeSize, size)
                    let renderer = ImageRenderer(content: card)
                    renderer.proposedSize = ProposedViewSize(width: width, height: nil)
                    let image = try XCTUnwrap(renderer.uiImage)
                    XCTAssertEqual(image.size.width, width, accuracy: 1)
                    XCTAssertGreaterThan(image.size.height, 180)
                }
            }
        }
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
            let model = VoiceModel(store: store, pause: .milliseconds(10), giveUp: .milliseconds(50)) { call in
                guard reachable else { throw LinkError.unreachable }
                return Reply(state: "complete", id: call.id, answer: "Yes")
            }
            let collector = PictureCollector(store: store)
            collector.add(.init(id: "screenshot", date: Date(), picture: .init(screen: true, bytes: Data([1]))))
            model.collector = collector
            let turn = Turn(id: "q", fromShortcut: true)
            model.begin(turn)
            model.submit(turn, .submit("q", audio: Data([1]), place: nil, pictures: collector.finish(send: true)))
            await turn.waitForEnd()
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

    /// The names mac/service.py and mac/extras.py expect.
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
