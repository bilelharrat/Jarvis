import SwiftUI
import UIKit
import XCTest
@testable import EdenCode

/// A streaming reply, smooth (2026-11-11; build 11's known issue: 9–11 ms of main thread for each
/// streamed answer on a long reply): the bubble is drawn at most every liveEvery, however fast
/// the Mac answers, and its Markdown is read a paragraph at a time, in paragraphs that sit where
/// a single Text puts them. What it costs: StreamSpeedTests and ComposerSpeedTests.
@MainActor
final class LiveReplyTests: XCTestCase {
    // MARK: - The streamed words

    /// However fast the answers come, the bubble is drawn at most every liveEvery: the newest
    /// words once it's up. Words gone (the reply's entry came) go at once.
    func testStreamedWordsAreDrawnAtMostEveryLiveEvery() async throws {
        final class Count: @unchecked Sendable { var draws = 0 }
        let model = SessionModel(id: 5, backend: Recorder())
        var view = PhoneView(id: 5)
        view.status = .working
        let count = Count()
        func watch() {
            withObservationTracking { _ = model.live } onChange: { Task { @MainActor in count.draws += 1; watch() } }
        }
        watch()
        for n in 1...10 {
            view.live = (1...n).map { "word\($0)" }.joined(separator: " ")
            view.v = "v\(n)"
            model.apply(view)
        }
        XCTAssertEqual(model.live, "word1", "the first words at once, the rest wait")
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(model.live, view.live, "the newest words once liveEvery is up")
        XCTAssertEqual(count.draws, 2, "ten answers, drawn twice")
        view.live = ""
        view.v = "done"
        model.apply(view)
        XCTAssertEqual(model.live, "", "the reply's entry took its place: at once")
    }

    // MARK: - The streaming reply's Markdown

    func testTheStreamingReplyIsCutIntoParagraphsOutsideCodeBlocks() {
        XCTAssertEqual(LiveMarkdown.paragraphs("One.\n\nTwo **bold**.\n\nThr").map(String.init), ["One.", "Two **bold**.", "Thr"])
        XCTAssertEqual(LiveMarkdown.paragraphs("A\n\n\nB").map(String.init), ["A", "\nB"])
        XCTAssertEqual(LiveMarkdown.paragraphs("Run:\n```\nnpm test\n\nnpm run lint\n```\n\nDone").map(String.init),
                       ["Run:\n```\nnpm test\n\nnpm run lint\n```", "Done"])
        XCTAssertEqual(LiveMarkdown.paragraphs("").map(String.init), [""])
    }

    /// The paragraphs done are read once; only the one being written is read again.
    func testOnlyTheParagraphBeingWrittenIsReadAgain() {
        let markdown = LiveMarkdown()
        let first = markdown.blocks(for: "One **two**.\n\nThree")
        XCTAssertEqual(first.map(\.id), [0, 1])
        XCTAssertEqual(String(first[0].text.characters), "One two.")
        let reads = markdown.reads
        let next = markdown.blocks(for: "One **two**.\n\nThree four")
        XCTAssertEqual(markdown.reads, reads + 1, "only the last paragraph was read again")
        XCTAssertEqual(next[0], first[0])
        XCTAssertEqual(String(next[1].text.characters), "Three four")
    }

    /// The streaming bubble's paragraphs sit exactly where a single Text puts them, so the
    /// reply doesn't move when its finished entry takes the bubble's place.
    func testTheStreamingBubbleIsAsTallAsTheReplyItBecomes() throws {
        let text = "All four are done: the **Windows** installer check passes.\n\nThe pairing sheet scans the `QR` code, two flaky tests wait for the server.\n\nAnd receipts load the last five turns."
        func height(_ view: some View) -> CGFloat {
            let host = UIHostingController(rootView: view.frame(width: 346.6))
            return host.sizeThatFits(in: CGSize(width: 346.6, height: 5000)).height
        }
        let live = height(LiveBubble(blocks: LiveMarkdown().blocks(for: text)))
        let whole = height(ReplyBubble(text: text, typing: true))
        XCTAssertEqual(live, whole, accuracy: 1.0)
    }
}
