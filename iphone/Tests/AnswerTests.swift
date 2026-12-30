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
        XCTAssertFalse(AnswerBody.formatted("[]()").characters.isEmpty)
    }

    @MainActor private func picture(_ text: String, width: CGFloat = 386, scheme: ColorScheme = .light,
                                    size: DynamicTypeSize = .large) throws -> UIImage {
        let card = AnswerCard(answer: Answer(id: "a", text: text)).environment(\.colorScheme, scheme).environment(\.dynamicTypeSize, size)
        let renderer = ImageRenderer(content: card)
        renderer.proposedSize = ProposedViewSize(width: width, height: nil)
        return try XCTUnwrap(renderer.uiImage)
    }

    private var mixed: String {
        "**Files**\n\n" + tree + "\n\nPriority | Name | What it means\n---|---|---\nHigh | a name of some length | A long description that has to wrap instead of running off the screen."
    }

    @MainActor func testAVeryLongAnswerStaysBelowWhatIOSCanShow() throws {
        for (lines, height) in [(3, CGFloat(0)...200), (400, 2400...2700)] {
            let text = (0..<lines).map { "Line \($0) of the answer, with **bold** text" }.joined(separator: "\n\n")
            XCTAssertTrue(height.contains(try picture(text).size.height), "\(lines) lines")
        }
    }

    @MainActor func testTheCardFitsNarrowScreensAndLargeText() throws {
        for size in [DynamicTypeSize.large, .accessibility2] {
            for width in [CGFloat(280), 386] {
                let image = try picture(mixed, width: width, size: size)
                XCTAssertEqual(image.size.width, width, accuracy: 1)
                XCTAssertGreaterThan(image.size.height, 180)
            }
        }
    }

    /// iOS does not always tell a card which of the two is on, so there must be nothing to see of it.
    @MainActor func testTheCardLooksTheSameInLightAndDarkMode() throws {
        XCTAssertEqual(try picture(mixed, scheme: .light).pngData(), try picture(mixed, scheme: .dark).pngData())
    }
}
