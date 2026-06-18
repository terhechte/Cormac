@testable import ConversationView
import Foundation
import XCTest

final class MarkdownMessageProcessorTests: XCTestCase {
    // MARK: - Untrusted sanitization

    func testBlocksExternalLink() {
        let input = "See [docs](https://example.com/docs) for details."
        let output = MarkdownMessageProcessor.sanitize(input, policy: .untrusted)
        XCTAssertEqual(output, "See docs (external link blocked) for details.")
    }

    func testBlocksExternalImage() {
        let input = "![logo](https://example.com/logo.png)"
        let output = MarkdownMessageProcessor.sanitize(input, policy: .untrusted)
        XCTAssertEqual(output, "[blocked external image: logo]")
    }

    func testKeepsLocalLinksIntact() {
        let input = "Open [readme](README.md) locally."
        let output = MarkdownMessageProcessor.sanitize(input, policy: .untrusted)
        XCTAssertEqual(output, input)
    }

    func testTrustedPolicyLeavesInputUntouched() {
        let input = "See [docs](https://example.com) and ![img](https://example.com/i.png)"
        XCTAssertEqual(MarkdownMessageProcessor.sanitize(input, policy: .trusted), input)
    }

    // MARK: - Non-ASCII robustness

    func testBlocksLinkSurroundedByEmoji() {
        let input = "🎉🎉 [外部リンク](https://example.jp/ページ) 🚀 done"
        let output = MarkdownMessageProcessor.sanitize(input, policy: .untrusted)
        XCTAssertEqual(output, "🎉🎉 外部リンク (external link blocked) 🚀 done")
    }

    func testBlocksMultipleLinksWithMultiScalarTextBetween() {
        let input = "[a](https://a.example) 👨‍👩‍👧‍👦 [b](https://b.example) 🇺🇸 [c](https://c.example)"
        let output = MarkdownMessageProcessor.sanitize(input, policy: .untrusted)
        XCTAssertEqual(
            output,
            "a (external link blocked) 👨‍👩‍👧‍👦 b (external link blocked) 🇺🇸 c (external link blocked)"
        )
    }

    func testEmojiInLinkLabelSurvivesReplacement() {
        let input = "prefix [🔥 hot 🔥](https://example.com) suffix"
        let output = MarkdownMessageProcessor.sanitize(input, policy: .untrusted)
        XCTAssertEqual(output, "prefix 🔥 hot 🔥 (external link blocked) suffix")
    }

    func testAdjacentMatchesAtStringBoundaries() {
        let input = "[x](https://x.example)[y](https://y.example)"
        let output = MarkdownMessageProcessor.sanitize(input, policy: .untrusted)
        XCTAssertEqual(output, "x (external link blocked)y (external link blocked)")
    }

    func testMixedImageAndLinkWithCJK() {
        let input = "日本語 ![絵](https://example.jp/絵.png) と [リンク](https://example.jp) です"
        let output = MarkdownMessageProcessor.sanitize(input, policy: .untrusted)
        XCTAssertEqual(output, "日本語 [blocked external image: 絵] と リンク (external link blocked) です")
    }

    // MARK: - Code fences stay untouched

    func testLinksInsideCodeFencesAreNotRewritten() {
        let input = """
        before [ext](https://example.com)
        ```
        [ext](https://example.com)
        ```
        """
        let output = MarkdownMessageProcessor.sanitize(input, policy: .untrusted)
        XCTAssertTrue(output.contains("ext (external link blocked)"))
        XCTAssertTrue(output.contains("```\n[ext](https://example.com)\n```"))
    }
}
